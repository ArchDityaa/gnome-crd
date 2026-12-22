#!/usr/bin/env python3
"""Daemon orkestrasi tunnel publik untuk form otorisasi CRD.

Menjalankan beberapa provider secara paralel (owned Cloudflare Named Tunnel /
Tailscale Funnel bila secret tersedia, localhost.run, Pinggy, Cloudflare quick
tunnel), memverifikasi tiap tunnel lewat endpoint /api/health dengan nonce,
memilih primary, failover otomatis, dan menulis state untuk server form serta
skrip workflow.

Subcommand: run, wait-ready, urls, signature, primary, stop, status.
Hanya standard library Python 3.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import threading
import time
from dataclasses import dataclass, field

LIB_DIR = os.path.dirname(os.path.abspath(__file__))
if LIB_DIR not in sys.path:
    sys.path.insert(0, LIB_DIR)
import tunnel_verify as verify  # noqa: E402

PRIORITIES = {
    "cloudflare-named": 10,
    "tailscale": 15,
    "localhost.run": 20,
    "pinggy": 30,
    "cloudflare": 40,
}
DEFAULT_ORDER = ["cloudflare-named", "tailscale", "localhost.run", "pinggy", "cloudflare"]
SECRET_ENV_KEYS = (
    "CRD_WEB_TOKEN",
    "CRD_WEB_E2E_KEY",
    "CLOUDFLARE_TUNNEL_TOKEN",
    "TS_AUTHKEY",
)


def env_float(name: str, default: float) -> float:
    try:
        return float(os.environ.get(name, str(default)))
    except ValueError:
        return default


def redact(text: str) -> str:
    if not text:
        return text
    for key in SECRET_ENV_KEYS:
        value = os.environ.get(key, "")
        if value and len(value) >= 4:
            text = text.replace(value, "<redacted>")
    return text


def atomic_write(path: str, text: str, mode: int = 0o600) -> None:
    tmp = f"{path}.tmp.{os.getpid()}.{threading.get_ident()}"
    with open(tmp, "w", encoding="utf-8") as handle:
        handle.write(text)
        handle.flush()
        os.fsync(handle.fileno())
    os.chmod(tmp, mode)
    os.replace(tmp, path)


def pid_alive(pid: int) -> bool:
    if pid <= 0:
        return False
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    try:
        with open(f"/proc/{pid}/stat", encoding="utf-8") as handle:
            state = handle.read().split(") ", 1)[1].split(" ", 1)[0]
        return state != "Z"
    except (OSError, IndexError):
        return True


class ProviderError(RuntimeError):
    pass


@dataclass
class ProviderState:
    name: str
    priority: int
    url: str | None = None
    alive: bool = False
    verified: bool = False
    latency_ms: int | None = None
    started_at: int = 0
    last_ok: int = 0
    last_error: str = ""
    fail_count: int = 0
    ready_at: float = 0.0
    pid: int | None = None
    extra: dict = field(default_factory=dict)


class BaseProvider:
    name = ""
    priority = 0
    initial_backoff = 2.0
    max_backoff = 30.0

    def __init__(self, manager: "TunnelManager") -> None:
        self.manager = manager
        self.state = ProviderState(name=self.name, priority=self.priority)

    def run(self) -> None:
        backoff = self.initial_backoff
        while not self.manager.stop_event.is_set():
            self.manager.provider_log(self.state, f"memulai provider ({self.name})")
            started = time.monotonic()
            error = ""
            try:
                self.attempt()
            except ProviderError as exc:
                error = str(exc)
            except Exception as exc:  # pragma: no cover - pertahanan terakhir
                error = f"{type(exc).__name__}: {exc}"
            finally:
                self._mark_dead(error)
            if self.manager.stop_event.is_set():
                break
            if time.monotonic() - started > 30:
                backoff = self.initial_backoff
            if self.manager.stop_event.wait(backoff):
                break
            backoff = min(backoff * 2, self.max_backoff)

    def attempt(self) -> None:
        raise NotImplementedError

    def _mark_ready(self, url: str) -> None:
        self.state.ready_at = time.monotonic()
        self.manager.provider_ready(self.state, url)

    def _mark_dead(self, error: str = "") -> None:
        if self.state.pid is not None:
            self.manager.clear_provider_pid(self.name)
            self.state.pid = None
        self.manager.provider_down(self.state, error)


class StreamingProvider(BaseProvider):
    def build_command(self, attempt_no: int) -> tuple[list[str], dict, str, str | None, str | None, float]:
        raise NotImplementedError

    def attempt(self) -> None:
        self._attempt_no = getattr(self, "_attempt_no", 0) + 1
        cmd, env, url_re_text, marker_re_text, fixed_url, start_timeout = self.build_command(self._attempt_no)
        url_re = re.compile(url_re_text) if url_re_text else None
        marker_re = re.compile(marker_re_text) if marker_re_text else None
        log_path = os.path.join(self.manager.state_dir, "tunnel-logs", f"{self.name}.log")
        os.makedirs(os.path.dirname(log_path), exist_ok=True)
        try:
            proc = subprocess.Popen(
                cmd,
                stdin=subprocess.DEVNULL,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                text=True,
                bufsize=1,
                env={**os.environ, **env},
                start_new_session=True,
            )
        except OSError as exc:
            raise ProviderError(f"gagal menjalankan {cmd[0]}: {exc}") from exc
        with open(log_path, "a", encoding="utf-8") as log_handle:
            log_handle.write(f"\n--- {time.strftime('%Y-%m-%d %H:%M:%S')} attempt {self._attempt_no} ---\n")
            log_handle.flush()
            self.state.pid = proc.pid
            self.manager.set_provider_pid(self.name, proc.pid)
            import queue

            lines: "queue.Queue[str]" = queue.Queue()
            eof = threading.Event()

            def _reader() -> None:
                try:
                    assert proc.stdout is not None
                    for line in proc.stdout:
                        lines.put(line.rstrip("\n"))
                finally:
                    eof.set()

            threading.Thread(target=_reader, daemon=True).start()
            deadline = time.monotonic() + start_timeout
            found_url = fixed_url
            marker_seen = marker_re is None
            ready = False
            last_error = ""
            try:
                while not self.manager.stop_event.is_set():
                    try:
                        line = lines.get(timeout=0.2)
                    except queue.Empty:
                        line = None
                    if line is not None:
                        safe = redact(line)
                        log_handle.write(safe + "\n")
                        log_handle.flush()
                        if marker_re is not None and marker_re.search(line):
                            marker_seen = True
                        if not found_url and url_re is not None:
                            match = url_re.search(line)
                            if match:
                                found_url = match.group(0).rstrip(".,;)")
                        if not ready and found_url and marker_seen:
                            ready = True
                            self._mark_ready(found_url)
                    done = eof.is_set() and lines.empty()
                    if done and proc.poll() is not None:
                        break
                    if not ready and time.monotonic() >= deadline:
                        raise ProviderError(f"timeout menunggu URL/registrasi ({int(start_timeout)}s)")
                    if ready and proc.poll() is not None and done:
                        break
                if not ready and proc.poll() is not None:
                    last_error = f"proses berhenti sebelum siap (exit {proc.returncode})"
                elif ready:
                    last_error = "proses tunnel berhenti"
            finally:
                terminate_group(proc)
                self.manager.clear_provider_pid(self.name)
                self.state.pid = None
            if self.manager.stop_event.is_set():
                return
            raise ProviderError(last_error or "proses tunnel berhenti")


def terminate_group(proc: subprocess.Popen) -> None:
    if proc.poll() is not None:
        try:
            proc.wait(timeout=0.2)
        except Exception:
            pass
        return
    try:
        os.killpg(proc.pid, signal.SIGTERM)
    except (ProcessLookupError, PermissionError, OSError):
        try:
            proc.terminate()
        except OSError:
            pass
    try:
        proc.wait(timeout=3)
    except subprocess.TimeoutExpired:
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except (ProcessLookupError, PermissionError, OSError):
            try:
                proc.kill()
            except OSError:
                pass
        try:
            proc.wait(timeout=2)
        except Exception:
            pass


class LocalhostRunProvider(StreamingProvider):
    name = "localhost.run"
    priority = PRIORITIES[name]

    def build_command(self, attempt_no: int):
        port = self.manager.port
        cmd = [
            "ssh",
            "-o", "StrictHostKeyChecking=no",
            "-o", "UserKnownHostsFile=/dev/null",
            "-o", "BatchMode=yes",
            "-o", "ConnectTimeout=10",
            "-o", "ExitOnForwardFailure=yes",
            "-o", "ServerAliveInterval=15",
            "-o", "ServerAliveCountMax=3",
            "-R", f"80:localhost:{port}",
            "nokey@localhost.run",
        ]
        return cmd, {}, r"https://[a-z0-9.-]+\.lhr\.life", None, None, env_float("CRD_TUNNEL_START_TIMEOUT", 25.0)


class PinggyProvider(StreamingProvider):
    name = "pinggy"
    priority = PRIORITIES[name]

    def build_command(self, attempt_no: int):
        port = self.manager.port
        cmd = [
            "ssh",
            "-o", "StrictHostKeyChecking=no",
            "-o", "UserKnownHostsFile=/dev/null",
            "-o", "BatchMode=yes",
            "-o", "ConnectTimeout=10",
            "-o", "ExitOnForwardFailure=yes",
            "-o", "ServerAliveInterval=15",
            "-o", "ServerAliveCountMax=3",
            "-p", "443",
            "-R0:localhost:" + str(port),
            "a.pinggy.io",
        ]
        regex = r"https://[a-z0-9.-]+\.(?:run\.pinggy-free\.link|free\.pinggy\.net|pinggy\.link|pinggy\.online)"
        return cmd, {}, regex, None, None, env_float("CRD_TUNNEL_START_TIMEOUT", 25.0)


class CloudflareQuickProvider(StreamingProvider):
    name = "cloudflare"
    priority = PRIORITIES[name]

    def build_command(self, attempt_no: int):
        cloudflared = self.manager.cloudflared
        if not cloudflared or not os.access(cloudflared, os.X_OK):
            raise ProviderError("cloudflared tidak tersedia")
        protocol = "quic" if attempt_no % 2 == 1 else "http2"
        cmd = [
            cloudflared, "tunnel", "--no-autoupdate",
            "--protocol", protocol,
            "--url", f"http://127.0.0.1:{self.manager.port}",
        ]
        return (
            cmd, {}, r"https://[a-z0-9-]+\.trycloudflare\.com",
            r"Registered tunnel connection", None,
            env_float("CRD_TUNNEL_CF_START_TIMEOUT", 45.0),
        )


class CloudflareNamedProvider(StreamingProvider):
    name = "cloudflare-named"
    priority = PRIORITIES[name]

    def __init__(self, manager: "TunnelManager", hostname: str, token: str) -> None:
        super().__init__(manager)
        self.hostname = hostname
        self.token = token

    def build_command(self, attempt_no: int):
        cloudflared = self.manager.cloudflared
        if not cloudflared or not os.access(cloudflared, os.X_OK):
            raise ProviderError("cloudflared tidak tersedia")
        cmd = [cloudflared, "tunnel", "--no-autoupdate", "run"]
        env = {"TUNNEL_TOKEN": self.token}
        return (
            cmd, env, r"$^", r"Registered tunnel connection",
            f"https://{self.hostname}",
            env_float("CRD_TUNNEL_CF_START_TIMEOUT", 45.0),
        )


class TailscaleFunnelProvider(BaseProvider):
    name = "tailscale"
    priority = PRIORITIES[name]

    def __init__(self, manager: "TunnelManager", authkey: str, binary: str) -> None:
        super().__init__(manager)
        self.authkey = authkey
        self.binary = binary

    def _cmd(self, *args: str) -> list[str]:
        if os.geteuid() == 0 or os.environ.get("CRD_TUNNEL_TEST_NO_SUDO") == "1":
            return [self.binary, *args]
        return ["sudo", "-n", self.binary, *args]

    def _run(self, *args: str, timeout: float = 30.0) -> str:
        proc = subprocess.run(
            self._cmd(*args), capture_output=True, text=True, timeout=timeout, check=False,
        )
        if proc.returncode != 0:
            detail = redact((proc.stderr or proc.stdout or "").strip())[:300]
            raise ProviderError(f"tailscale {' '.join(args[:1])} gagal: {detail or proc.returncode}")
        return proc.stdout

    def attempt(self) -> None:
        hostname = os.environ.get("CRD_TS_HOSTNAME", "").strip() or f"crd-auth-{os.getpid() % 10000:04d}"
        self._run(
            "up", f"--authkey={self.authkey}", f"--hostname={hostname}",
            "--accept-routes=false", "--accept-dns=false", timeout=40.0,
        )
        port = str(self.manager.port)
        self._run("funnel", "--bg", port, timeout=25.0)
        status_raw = self._run("status", "--json", timeout=15.0)
        try:
            status = json.loads(status_raw)
            dns_name = str(status["Self"]["DNSName"]).rstrip(".")
        except (ValueError, KeyError, TypeError) as exc:
            raise ProviderError("gagal membaca status Tailscale") from exc
        if not dns_name.endswith(".ts.net") or not verify.HOST_RE.match(dns_name):
            raise ProviderError(f"DNSName Tailscale tidak valid: {dns_name}")
        self._mark_ready(f"https://{dns_name}")
        while not self.manager.stop_event.wait(10.0):
            result = subprocess.run(
                self._cmd("funnel", "status"), capture_output=True, text=True, timeout=15, check=False,
            )
            if result.returncode != 0:
                raise ProviderError("tailscale funnel tidak aktif")
        self._mark_dead("")


class TunnelManager:
    def __init__(self, state_dir: str, port: int, cloudflared: str) -> None:
        self.state_dir = state_dir
        self.port = port
        self.cloudflared = cloudflared
        self.token = os.environ.get("CRD_WEB_TOKEN", "")
        self.nonce = os.environ.get("CRD_WEB_HEALTH_NONCE", "")
        self.stop_event = threading.Event()
        self.lock = threading.RLock()
        self.providers: list[BaseProvider] = []
        self.primary: ProviderState | None = None
        self.primary_url = ""
        self.signature = ""
        self.pids: dict[str, int] = {}
        self.probe_interval = env_float("CRD_TUNNEL_PROBE_INTERVAL", 6.0)
        self.probe_initial = env_float("CRD_TUNNEL_PROBE_INITIAL", 1.0)
        os.makedirs(os.path.join(state_dir, "tunnel-logs"), exist_ok=True)

    def event(self, message: str) -> None:
        print(f"[{time.strftime('%H:%M:%S')}] {redact(message)}", flush=True)

    def provider_log(self, state: ProviderState, message: str) -> None:
        self.event(f"[{state.name}] {message}")

    def _state_path(self, name: str) -> str:
        return os.path.join(self.state_dir, name)

    def set_provider_pid(self, name: str, pid: int) -> None:
        with self.lock:
            self.pids[name] = pid
            atomic_write(self._state_path("tunnel-pids.json"), json.dumps(self.pids))

    def clear_provider_pid(self, name: str) -> None:
        with self.lock:
            self.pids.pop(name, None)
            atomic_write(self._state_path("tunnel-pids.json"), json.dumps(self.pids))

    def provider_ready(self, state: ProviderState, url: str) -> None:
        with self.lock:
            state.url = url
            state.alive = True
            state.verified = False
            state.fail_count = 0
            state.last_error = ""
            state.started_at = int(time.time())
            self.provider_log(state, f"kandidat URL siap: {url}; menunggu verifikasi publik")
            self._write_state_locked()

    def provider_down(self, state: ProviderState, error: str = "") -> None:
        with self.lock:
            was_verified = state.verified
            state.alive = False
            state.verified = False
            state.fail_count = 0
            if error:
                state.last_error = redact(error)[:300]
            if was_verified:
                self.event(f"[DOWN] {state.name} {state.url or ''} {error}".strip())
            self._recompute_locked()
            self._write_state_locked()

    def probe_update(self, state: ProviderState, url: str, ok: bool, latency: int | None, error: str) -> None:
        with self.lock:
            if state.url != url or not state.alive:
                return
            now = int(time.time())
            if ok:
                became = not state.verified
                state.verified = True
                state.latency_ms = latency
                state.last_ok = now
                state.last_error = ""
                state.fail_count = 0
                if became:
                    self.event(f"[READY] {state.name} {url} latency={latency}ms")
            else:
                state.fail_count += 1
                state.last_error = redact(error)[:200]
                was_verified = state.verified
                threshold = 2 if was_verified else 1
                if state.fail_count >= threshold:
                    state.verified = False
                    if was_verified:
                        self.event(f"[DEGRADED] {state.name} {url}: {state.last_error}")
                if not was_verified and state.fail_count == 1:
                    self.provider_log(state, f"belum sehat: {state.last_error}")
            self._recompute_locked()
            self._write_state_locked()

    def _recompute_locked(self) -> None:
        candidates = [p.state for p in self.providers if p.state.verified and p.state.url]
        if not candidates:
            if self.primary is not None:
                self.event(f"[PRIMARY] (kosong) {self.primary.name} tidak sehat")
                self.primary = None
            return
        chosen = sorted(candidates, key=lambda item: (item.priority, item.name))[0]
        if chosen is not self.primary or chosen.url != self.primary_url:
            old = self.primary_url
            self.primary = chosen
            self.primary_url = chosen.url or ""
            if old != self.primary_url:
                self.event(f"[PRIMARY] {chosen.name} {self.primary_url}")

    def _write_state_locked(self) -> None:
        providers_payload = []
        for provider in sorted(self.providers, key=lambda p: (p.state.priority, p.state.name)):
            item = provider.state
            providers_payload.append({
                "name": item.name,
                "priority": item.priority,
                "url": item.url,
                "alive": item.alive,
                "verified": item.verified,
                "latency_ms": item.latency_ms,
                "last_ok": item.last_ok,
                "last_error": item.last_error,
            })
        primary = None
        if self.primary is not None and self.primary.verified and self.primary.url:
            primary = {"name": self.primary.name, "url": self.primary.url}
        payload = {
            "updated_at": int(time.time()),
            "primary": primary,
            "providers": providers_payload,
        }
        atomic_write(self._state_path("tunnel-state.json"), json.dumps(payload, indent=2))
        verified_urls = sorted(item["url"] for item in providers_payload if item["verified"] and item["url"])
        signature = "|".join(verified_urls)
        primary_url = primary["url"] if primary else ""
        if signature != self.signature:
            self.signature = signature
            atomic_write(self._state_path("tunnel-signature"), signature)
        if primary_url != self.primary_url:
            self.primary_url = primary_url
        atomic_write(self._state_path("primary-url"), primary_url)

    def _probe_loop(self, provider: BaseProvider) -> None:
        state = provider.state
        last_probe = 0.0
        while not self.stop_event.is_set():
            if not state.alive or not state.url:
                self.stop_event.wait(0.2)
                continue
            now = time.monotonic()
            interval = self.probe_interval if state.verified else self.probe_initial
            if now - last_probe < interval:
                self.stop_event.wait(0.15)
                continue
            last_probe = now
            url = state.url
            ok, latency, error = verify.probe_tunnel(url, self.token, self.nonce)
            self.probe_update(state, url, ok, latency, error)

    def run(self) -> int:
        if not self.token or not self.nonce:
            self.event("CRD_WEB_TOKEN dan CRD_WEB_HEALTH_NONCE wajib diset")
            return 1
        self.providers = build_providers(self)
        if not self.providers:
            self.event("Tidak ada provider tunnel yang tersedia/dikonfigurasi")
            return 1
        self.event("Provider aktif: " + ", ".join(f"{p.name}({p.priority})" for p in self.providers))
        atomic_write(self._state_path("tunnel-manager.pid"), str(os.getpid()))
        self._write_state_locked()
        threads: list[threading.Thread] = []
        for provider in self.providers:
            pt = threading.Thread(target=provider.run, name=f"prov-{provider.name}", daemon=True)
            qt = threading.Thread(target=self._probe_loop, args=(provider,), name=f"probe-{provider.name}", daemon=True)
            pt.start()
            qt.start()
            threads.extend([pt, qt])

        def _stop(_signum, _frame):
            self.stop_event.set()

        signal.signal(signal.SIGTERM, _stop)
        signal.signal(signal.SIGINT, _stop)
        while not self.stop_event.wait(0.5):
            pass
        self.event("Menghentikan semua provider tunnel...")
        for thread in threads:
            thread.join(timeout=4.0)
        for pid in list(self.pids.values()):
            try:
                os.killpg(pid, signal.SIGKILL)
            except (ProcessLookupError, PermissionError, OSError):
                pass
        with self.lock:
            self.pids.clear()
            atomic_write(self._state_path("tunnel-pids.json"), "{}")
            for provider in self.providers:
                provider.state.alive = False
                provider.state.verified = False
            self.primary = None
            self._write_state_locked()
        try:
            os.remove(self._state_path("tunnel-manager.pid"))
        except OSError:
            pass
        return 0


def _clean_hostname(raw: str) -> str | None:
    value = raw.strip().lower()
    if "://" in value:
        from urllib.parse import urlsplit
        value = urlsplit(value).hostname or ""
    value = value.rstrip(".")
    if value and verify.HOST_RE.match(value) and "/" not in value:
        return value
    return None


def build_providers(manager: TunnelManager) -> list[BaseProvider]:
    raw = (
        os.environ.get("CRD_TUNNEL_PROVIDERS", "").strip()
        or os.environ.get("CRD_TUNNEL_PROVIDER_CONFIG", "").strip()
    )
    order = [item.strip() for item in raw.split(",") if item.strip()] or list(DEFAULT_ORDER)
    providers: list[BaseProvider] = []
    seen: set[str] = set()
    for key in order:
        key = "cloudflare-named" if key == "owned" else ("localhost.run" if key == "lhr" else key)
        if key in seen:
            continue
        seen.add(key)
        if key == "cloudflare-named":
            token = os.environ.get("CLOUDFLARE_TUNNEL_TOKEN", "").strip()
            host_raw = os.environ.get("CLOUDFLARE_TUNNEL_HOSTNAME", "") or os.environ.get("CRD_TUNNEL_HOSTNAME", "")
            host = _clean_hostname(host_raw)
            if token and host:
                providers.append(CloudflareNamedProvider(manager, host, token))
            elif token or host_raw:
                manager.event("Provider cloudflare-named dilewati: butuh CLOUDFLARE_TUNNEL_TOKEN dan CLOUDFLARE_TUNNEL_HOSTNAME")
        elif key == "tailscale":
            authkey = os.environ.get("TS_AUTHKEY", "").strip()
            binary = shutil.which("tailscale") or ("/usr/bin/tailscale" if os.path.exists("/usr/bin/tailscale") else "")
            if authkey and binary:
                providers.append(TailscaleFunnelProvider(manager, authkey, binary))
            elif authkey:
                manager.event("Provider tailscale dilewati: binary tailscale tidak ditemukan")
        elif key == "localhost.run":
            if shutil.which("ssh"):
                providers.append(LocalhostRunProvider(manager))
            else:
                manager.event("Provider localhost.run dilewati: ssh tidak ditemukan")
        elif key == "pinggy":
            if shutil.which("ssh"):
                providers.append(PinggyProvider(manager))
            else:
                manager.event("Provider pinggy dilewati: ssh tidak ditemukan")
        elif key == "cloudflare":
            if manager.cloudflared and os.access(manager.cloudflared, os.X_OK):
                providers.append(CloudflareQuickProvider(manager))
            else:
                manager.event("Provider cloudflare dilewati: cloudflared tidak tersedia")
        else:
            manager.event(f"Provider tidak dikenal dilewati: {key}")
    return providers


def load_state(state_dir: str) -> dict:
    try:
        with open(os.path.join(state_dir, "tunnel-state.json"), encoding="utf-8") as handle:
            data = json.load(handle)
        if isinstance(data, dict):
            data.setdefault("providers", [])
            return data
    except (OSError, ValueError):
        pass
    return {"providers": [], "primary": None}


def _print_urls(state: dict, role_by_url: dict[str, str] | None = None) -> None:
    primary = state.get("primary") or {}
    primary_url = primary.get("url", "")
    providers = [p for p in state.get("providers", []) if p.get("verified") and p.get("url")]
    providers.sort(key=lambda p: (0 if p.get("url") == primary_url else 1, p.get("priority", 99), p.get("name", "")))
    for item in providers:
        role = "primary" if item.get("url") == primary_url else "backup"
        latency = item.get("latency_ms")
        latency_text = str(latency) if isinstance(latency, int) else "-"
        print(f"{item.get('name', '')}\t{item.get('url', '')}\t{role}\t{latency_text}")


def cmd_wait_ready(state_dir: str, timeout: float) -> int:
    start = time.monotonic()
    while True:
        state = load_state(state_dir)
        primary = state.get("primary") or {}
        verified = [p for p in state.get("providers", []) if p.get("verified") and p.get("url")]
        if primary.get("url") and verified:
            chosen = next((p for p in verified if p.get("url") == primary.get("url")), verified[0])
            latency = chosen.get("latency_ms")
            print(f"READY\t{chosen.get('name', '')}\t{chosen.get('url', '')}\t{latency if latency is not None else '-'}", flush=True)
            return 0
        pid_path = os.path.join(state_dir, "tunnel-manager.pid")
        try:
            with open(pid_path, encoding="utf-8") as handle:
                manager_pid = int(handle.read().strip())
            if not pid_alive(manager_pid) and os.path.exists(os.path.join(state_dir, "tunnel-state.json")):
                print("tunnel manager berhenti sebelum tunnel siap", file=sys.stderr)
                return 2
        except (OSError, ValueError):
            pass
        if time.monotonic() - start >= timeout:
            print("batas waktu menunggu tunnel publik siap", file=sys.stderr)
            return 1
        time.sleep(0.2)


def cmd_stop(state_dir: str) -> int:
    pid_path = os.path.join(state_dir, "tunnel-manager.pid")
    pids: dict[str, int] = {}
    try:
        with open(os.path.join(state_dir, "tunnel-pids.json"), encoding="utf-8") as handle:
            raw = json.load(handle)
        if isinstance(raw, dict):
            pids = {str(k): int(v) for k, v in raw.items() if isinstance(v, (int, float))}
    except (OSError, ValueError):
        pass
    try:
        with open(pid_path, encoding="utf-8") as handle:
            manager_pid = int(handle.read().strip())
    except (OSError, ValueError):
        manager_pid = 0
    if manager_pid and pid_alive(manager_pid):
        try:
            os.kill(manager_pid, signal.SIGTERM)
        except OSError:
            pass
        deadline = time.monotonic() + 5.0
        while time.monotonic() < deadline and pid_alive(manager_pid):
            time.sleep(0.1)
        if pid_alive(manager_pid):
            try:
                os.kill(manager_pid, signal.SIGKILL)
            except OSError:
                pass
    for pid in pids.values():
        if pid_alive(pid):
            try:
                os.killpg(pid, signal.SIGTERM)
            except (ProcessLookupError, PermissionError, OSError):
                try:
                    os.kill(pid, signal.SIGTERM)
                except OSError:
                    pass
    deadline = time.monotonic() + 1.5
    while time.monotonic() < deadline and any(pid_alive(pid) for pid in pids.values()):
        time.sleep(0.1)
    for pid in pids.values():
        if pid_alive(pid):
            try:
                os.killpg(pid, signal.SIGKILL)
            except (ProcessLookupError, PermissionError, OSError):
                try:
                    os.kill(pid, signal.SIGKILL)
                except OSError:
                    pass
    for name in ("tunnel-manager.pid", "tunnel-pids.json"):
        try:
            os.remove(os.path.join(state_dir, name))
        except OSError:
            pass
    return 0


def cmd_status(state_dir: str) -> int:
    state = load_state(state_dir)
    print(json.dumps(state, indent=2, ensure_ascii=False))
    return 0


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(prog="tunnel-manager.py")
    sub = parser.add_subparsers(dest="command", required=True)
    run_p = sub.add_parser("run")
    run_p.add_argument("--state-dir", required=True)
    run_p.add_argument("--port", type=int, required=True)
    run_p.add_argument("--cloudflared", default=os.environ.get("CLOUDFLARED", "/tmp/cloudflared"))
    for name in ("wait-ready",):
        p = sub.add_parser(name)
        p.add_argument("--state-dir", required=True)
        p.add_argument("--timeout", type=float, default=env_float("CRD_TUNNEL_PUBLIC_TIMEOUT", 900.0))
    for name in ("urls", "signature", "primary", "stop", "status"):
        p = sub.add_parser(name)
        p.add_argument("--state-dir", required=True)
    args = parser.parse_args(argv)

    if args.command == "run":
        return TunnelManager(args.state_dir, args.port, args.cloudflared).run()
    if args.command == "wait-ready":
        return cmd_wait_ready(args.state_dir, args.timeout)
    if args.command == "urls":
        state = load_state(args.state_dir)
        if not state.get("primary"):
            return 1
        _print_urls(state)
        return 0
    if args.command == "signature":
        try:
            with open(os.path.join(args.state_dir, "tunnel-signature"), encoding="utf-8") as handle:
                sys.stdout.write(handle.read())
        except OSError:
            pass
        return 0
    if args.command == "primary":
        try:
            with open(os.path.join(args.state_dir, "primary-url"), encoding="utf-8") as handle:
                sys.stdout.write(handle.read())
        except OSError:
            pass
        return 0
    if args.command == "stop":
        return cmd_stop(args.state_dir)
    if args.command == "status":
        return cmd_status(args.state_dir)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
