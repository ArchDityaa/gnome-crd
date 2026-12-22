"""Unit test untuk validasi perintah form otorisasi CRD.

Jalankan: python3 -m unittest discover -s tests -v
"""

from __future__ import annotations

import base64
import hashlib
import hmac
import importlib.util
import json
import os
import pathlib
import socket
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from http.client import HTTPConnection
from http.server import ThreadingHTTPServer

SERVER = pathlib.Path(__file__).resolve().parents[1] / "scripts" / "crd-web-auth.py"
SPEC = importlib.util.spec_from_file_location("crd_web_auth", SERVER)
assert SPEC and SPEC.loader
crd = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(crd)

GOOGLE_CMD = (
    'DISPLAY= /opt/google/chrome-remote-desktop/start-host '
    '--code="4/0AbCdEf_123-xyz" '
    '--redirect-url="https://remotedesktop.google.com/_/oauthredirect" '
    '--name=$(hostname)'
)
CANONICAL = (
    'DISPLAY= /opt/google/chrome-remote-desktop/start-host '
    '--code="4/0AbCdEf_123-xyz" '
    '--redirect-url="https://remotedesktop.google.com/_/oauthredirect"'
)


class NormalizeCommandTest(unittest.TestCase):
    def test_google_command_is_rebuilt_without_name(self) -> None:
        command, error = crd.normalize_command(GOOGLE_CMD)
        self.assertIsNone(error)
        self.assertEqual(command, CANONICAL)

    def test_command_without_display_prefix_is_accepted(self) -> None:
        raw = GOOGLE_CMD.removeprefix("DISPLAY= ")
        command, error = crd.normalize_command(raw)
        self.assertIsNone(error)
        self.assertEqual(command, CANONICAL)

    def test_redirect_url_is_optional(self) -> None:
        raw = (
            "/opt/google/chrome-remote-desktop/start-host "
            '--code="4/0AbCdEf_123-xyz"'
        )
        command, error = crd.normalize_command(raw)
        self.assertIsNone(error)
        self.assertEqual(command, CANONICAL)

    def test_rejects_comment_payload(self) -> None:
        raw = "DISPLAY=:0 rm -rf / # start-host --code=abcdefgh"
        command, error = crd.normalize_command(raw)
        self.assertIsNone(command)
        self.assertIn("tidak diizinkan", error or "")

    def test_rejects_shell_metacharacters(self) -> None:
        raw = GOOGLE_CMD + " ; id"
        command, error = crd.normalize_command(raw)
        self.assertIsNone(command)
        self.assertIn("tidak diizinkan", error or "")

    def test_rejects_unknown_trailing_arguments(self) -> None:
        raw = GOOGLE_CMD + " id"
        command, error = crd.normalize_command(raw)
        self.assertIsNone(command)
        self.assertIn("argumen", error or "")

    def test_rejects_wrong_redirect_url(self) -> None:
        raw = GOOGLE_CMD.replace(
            "https://remotedesktop.google.com/_/oauthredirect",
            "https://evil.example/oauth",
        )
        command, error = crd.normalize_command(raw)
        self.assertIsNone(command)
        self.assertIn("redirect-url", error or "")

    def test_rejects_short_or_unsafe_code(self) -> None:
        for code in ("abc", "$(id)", "abc;defgh"):
            with self.subTest(code=code):
                raw = (
                    "/opt/google/chrome-remote-desktop/start-host "
                    f'--code="{code}"'
                )
                command, error = crd.normalize_command(raw)
                self.assertIsNone(command)
                self.assertIsNotNone(error)

    def test_rejects_missing_start_host(self) -> None:
        raw = 'DISPLAY= /opt/something --code="4/0AbCdEf_123-xyz"'
        command, error = crd.normalize_command(raw)
        self.assertIsNone(command)
        self.assertIn("start-host", error or "")

    def test_rejects_empty_and_multiline(self) -> None:
        for raw in ("", "   ", GOOGLE_CMD + "\n" + GOOGLE_CMD):
            with self.subTest(raw=raw):
                command, error = crd.normalize_command(raw)
                self.assertIsNone(command)
                self.assertIsNotNone(error)


class PublicModeGateTest(unittest.TestCase):
    """Gate rate-limit + cap submit khusus mode publik."""

    def setUp(self) -> None:
        crd.PUBLIC_MODE = True
        crd._SUBMIT_TIMES.clear()
        crd._SUBMIT_ACCEPTED = 0

    def tearDown(self) -> None:
        crd.PUBLIC_MODE = False
        crd.PUBLIC_RATE_LIMIT = 10
        crd.PUBLIC_SUBMIT_CAP = 3
        crd._SUBMIT_TIMES.clear()
        crd._SUBMIT_ACCEPTED = 0

    def test_gate_is_noop_when_public_mode_off(self) -> None:
        crd.PUBLIC_MODE = False
        for _ in range(20):
            self.assertIsNone(crd._public_gate())

    def test_rate_limit_blocks_after_limit(self) -> None:
        crd.PUBLIC_RATE_LIMIT = 3
        self.assertIsNone(crd._public_gate())
        self.assertIsNone(crd._public_gate())
        self.assertIsNone(crd._public_gate())
        error = crd._public_gate()
        self.assertIsNotNone(error)
        self.assertIn("Terlalu banyak percobaan", error or "")

    def test_rate_limit_window_frees_slots(self) -> None:
        crd.PUBLIC_RATE_LIMIT = 1
        crd.PUBLIC_RATE_WINDOW = 60
        self.assertIsNone(crd._public_gate())
        self.assertIsNotNone(crd._public_gate())
        # Geser manual semua catatan ke masa lalu -> jendela kosong lagi.
        crd._SUBMIT_TIMES[:] = [t - crd.PUBLIC_RATE_WINDOW - 1 for t in crd._SUBMIT_TIMES]
        self.assertIsNone(crd._public_gate())

    def test_cap_blocks_after_accepted_submissions(self) -> None:
        crd.PUBLIC_SUBMIT_CAP = 2
        self.assertIsNone(crd._public_gate())
        crd._SUBMIT_ACCEPTED = 2
        error = crd._public_gate()
        self.assertIsNotNone(error)
        self.assertIn("Batas percobaan", error or "")

    def test_cap_does_not_block_rejected_attempts(self) -> None:
        # Percobaan yang ditolak (rate limit) tidak mengubah counter cap.
        crd.PUBLIC_SUBMIT_CAP = 1
        crd.PUBLIC_RATE_LIMIT = 1
        self.assertIsNone(crd._public_gate())
        crd._SUBMIT_ACCEPTED = 1
        # Rate limit penuh -> error rate limit, bukan cap.
        self.assertIn("Terlalu banyak percobaan", crd._public_gate() or "")


class PublicModePageTest(unittest.TestCase):
    """Banner risiko mode publik di halaman form."""

    def test_banner_is_hidden_by_default(self) -> None:
        page = crd._page().decode("utf-8")
        self.assertIn('id="public-banner" hidden', page)
        self.assertIn("var PUBLIC_MODE = false", page)

    def test_banner_is_active_in_public_mode(self) -> None:
        crd.PUBLIC_MODE = True
        try:
            page = crd._page().decode("utf-8")
        finally:
            crd.PUBLIC_MODE = False
        self.assertIn("var PUBLIC_MODE = true", page)

    def test_banner_has_translations_for_both_locales(self) -> None:
        page = crd._page().decode("utf-8")
        self.assertIn('data-i18n="public.title"', page)
        self.assertIn('"public.title":', page)
        self.assertIn('"public.desc":', page)
        # ID + EN -> kunci public.* masing-masing 2x di kamus I18N.
        self.assertEqual(page.count('"public.desc":'), 2)


class E2ECryptoTest(unittest.TestCase):
    def setUp(self) -> None:
        self.old_key = crd.E2E_KEY
        crd.E2E_KEY = "ABCD1234EFGH5678"

    def tearDown(self) -> None:
        crd.E2E_KEY = self.old_key

    def _encrypt(self, command: str, key: str) -> dict:
        normalized = crd.normalize_e2e_key(key)
        derived = hashlib.pbkdf2_hmac(
            "sha256", normalized.encode(), b"crd-e2e-v1", 120000, dklen=64
        )
        iv = os.urandom(16)
        plaintext = json.dumps({"v": 1, "command": command, "ts": 1}).encode()
        proc = subprocess.run(
            ["openssl", "enc", "-e", "-aes-256-cbc", "-nosalt",
             "-K", derived[:32].hex(), "-iv", iv.hex()],
            input=plaintext, capture_output=True, check=True,
        )
        cipher = proc.stdout
        mac = hmac.new(derived[32:], iv + cipher, hashlib.sha256).digest()
        return {
            "v": 1,
            "iv": base64.b64encode(iv).decode(),
            "ct": base64.b64encode(cipher).decode(),
            "mac": base64.b64encode(mac).decode(),
        }

    def test_normalizes_key(self) -> None:
        self.assertEqual(crd.normalize_e2e_key("abcd-1234 efgh_5678"), "ABCD1234EFGH5678")

    def test_decrypts_webcrypto_payload(self) -> None:
        payload = self._encrypt(GOOGLE_CMD, "ABCD-1234-EFGH-5678")
        command, error = crd.decrypt_e2e_payload(payload)
        self.assertIsNone(error)
        self.assertEqual(command, GOOGLE_CMD)

    def test_rejects_wrong_key_and_tampering(self) -> None:
        payload = self._encrypt(GOOGLE_CMD, "ABCD1234EFGH5678")
        wrong = dict(payload)
        wrong["mac"] = base64.b64encode(b"x" * 32).decode()
        command, error = crd.decrypt_e2e_payload(wrong)
        self.assertIsNone(command)
        self.assertIn("Kunci E2E", error or "")
        crd.E2E_KEY = "ZZZZ1234EFGH5678"
        command, error = crd.decrypt_e2e_payload(payload)
        self.assertIsNone(command)
        self.assertIn("Kunci E2E", error or "")

    def test_rejects_malformed_payload(self) -> None:
        for payload in ({}, {"v": 2}, {"v": 1, "iv": "!!", "ct": "", "mac": ""}, "text"):
            with self.subTest(payload=payload):
                command, error = crd.decrypt_e2e_payload(payload)
                self.assertIsNone(command)
                self.assertIsNotNone(error)


class HeaderAuthServerTest(unittest.TestCase):
    def setUp(self) -> None:
        self.temp_dir = tempfile.TemporaryDirectory()
        self.root = pathlib.Path(self.temp_dir.name)
        self.old = {
            "STATE_DIR": crd.STATE_DIR,
            "COMMAND_FILE": crd.COMMAND_FILE,
            "PROCESSING_FILE": crd.PROCESSING_FILE,
            "STATUS_FILE": crd.STATUS_FILE,
            "TOKEN": crd.TOKEN,
            "E2E_KEY": crd.E2E_KEY,
            "HEALTH_NONCE": crd.HEALTH_NONCE,
            "PUBLIC_MODE": crd.PUBLIC_MODE,
        }
        crd.STATE_DIR = str(self.root)
        crd.COMMAND_FILE = str(self.root / "command")
        crd.PROCESSING_FILE = str(self.root / "command.processing")
        crd.STATUS_FILE = str(self.root / "status.json")
        crd.TOKEN = "test-token"
        crd.E2E_KEY = "ABCD1234EFGH5678"
        crd.HEALTH_NONCE = "nonce-123"
        crd.PUBLIC_MODE = False
        crd._SUBMIT_TIMES.clear()
        crd._SUBMIT_ACCEPTED = 0
        self.server = ThreadingHTTPServer(("127.0.0.1", 0), crd.Handler)
        self.port = self.server.server_address[1]
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()

    def tearDown(self) -> None:
        self.server.shutdown()
        self.server.server_close()
        self.thread.join(timeout=2)
        for name, value in self.old.items():
            setattr(crd, name, value)
        self.temp_dir.cleanup()

    def request(self, method: str, path: str, body: bytes | None = None,
                headers: dict[str, str] | None = None) -> tuple[int, bytes, dict[str, str]]:
        conn = HTTPConnection("127.0.0.1", self.port, timeout=5)
        try:
            conn.request(method, path, body=body, headers=headers or {})
            response = conn.getresponse()
            data = response.read()
            return response.status, data, dict(response.getheaders())
        finally:
            conn.close()

    def encrypted_body(self, command: str, key: str = "ABCD1234EFGH5678") -> bytes:
        payload = E2ECryptoTest._encrypt(self, command, key)
        return json.dumps(payload).encode()

    def test_page_is_served_without_token_and_uses_fragment(self) -> None:
        status, body, _ = self.request("GET", "/")
        text = body.decode()
        self.assertEqual(status, 200)
        self.assertIn('var BASE = "/api"', text)
        self.assertIn("window.location.hash", text)
        self.assertIn("encryptCommand", text)
        self.assertNotIn("test-token", text)

    def test_health_requires_header_and_returns_nonce(self) -> None:
        status, _, _ = self.request("GET", "/api/health")
        self.assertEqual(status, 404)
        status, body, _ = self.request("GET", "/api/health", headers={"X-CRD-Token": "test-token"})
        self.assertEqual(status, 200)
        self.assertEqual(json.loads(body), {"ok": True, "nonce": "nonce-123"})
        status, _, _ = self.request("GET", "/api/health", headers={"X-CRD-Token": "wrong"})
        self.assertEqual(status, 404)

    def test_old_token_path_is_rejected(self) -> None:
        status, _, _ = self.request("GET", "/test-token/status", headers={"X-CRD-Token": "test-token"})
        self.assertEqual(status, 404)

    def test_status_includes_tunnels_without_secrets(self) -> None:
        (self.root / "tunnel-state.json").write_text(json.dumps({
            "primary": {"name": "localhost.run", "url": "https://abc.app.lhr.life"},
            "providers": [
                {"name": "localhost.run", "url": "https://abc.app.lhr.life", "verified": True,
                 "latency_ms": 42, "priority": 20, "last_error": "internal"},
                {"name": "pinggy", "url": "https://def.run.pinggy-free.link", "verified": False,
                 "priority": 30},
            ],
        }))
        status, body, _ = self.request("GET", "/api/status", headers={"X-CRD-Token": "test-token"})
        data = json.loads(body)
        self.assertEqual(status, 200)
        self.assertTrue(data["e2e_required"])
        self.assertEqual(data["tunnels"], [
            {"name": "localhost.run", "url": "https://abc.app.lhr.life",
             "primary": True, "latency_ms": 42},
        ])

    def test_submit_requires_header_and_encrypted_payload(self) -> None:
        status, _, _ = self.request(
            "POST", "/api/submit", body=b'{"v":1}', headers={"Content-Type": "application/json"}
        )
        self.assertEqual(status, 404)
        status, _, _ = self.request(
            "POST", "/api/submit",
            body=json.dumps({"v": 1, "iv": "x", "ct": "y", "mac": "z"}).encode(),
            headers={"X-CRD-Token": "test-token", "Content-Type": "application/json"},
        )
        self.assertEqual(status, 400)
        self.assertFalse(pathlib.Path(crd.COMMAND_FILE).exists())

    def test_submit_accepts_encrypted_command(self) -> None:
        crd.set_status(
            "waiting",
            "Menunggu perintah Chrome Remote Desktop...",
            deadline=int(time.time()) + 60,
        )
        status, body, _ = self.request(
            "POST", "/api/submit", body=self.encrypted_body(GOOGLE_CMD),
            headers={"X-CRD-Token": "test-token", "Content-Type": "application/json"},
        )
        self.assertEqual(status, 202, body)
        self.assertTrue(json.loads(body)["ok"])
        self.assertEqual(pathlib.Path(crd.COMMAND_FILE).read_text().strip(), CANONICAL)
        self.assertEqual(crd.read_status()["state"], "queued")
        status, body, _ = self.request(
            "POST", "/api/submit", body=self.encrypted_body(GOOGLE_CMD),
            headers={"X-CRD-Token": "test-token", "Content-Type": "application/json"},
        )
        self.assertEqual(status, 409)

    def test_submit_rejects_wrong_e2e_key(self) -> None:
        status, body, _ = self.request(
            "POST", "/api/submit", body=self.encrypted_body(GOOGLE_CMD, "ZZZZ1234EFGH5678"),
            headers={"X-CRD-Token": "test-token", "Content-Type": "application/json"},
        )
        self.assertEqual(status, 400)
        self.assertIn("Kunci E2E", json.loads(body)["error"])

    def test_submit_rejects_expired_deadline_before_public_gate(self) -> None:
        crd.set_status(
            "waiting",
            "Menunggu perintah Chrome Remote Desktop...",
            deadline=int(time.time()) - 1,
        )
        crd.PUBLIC_MODE = True
        status, body, _ = self.request(
            "POST", "/api/submit", body=self.encrypted_body(GOOGLE_CMD),
            headers={"X-CRD-Token": "test-token", "Content-Type": "application/json"},
        )
        self.assertEqual(status, 409)
        self.assertIn("Waktu tunggu", json.loads(body)["error"])
        self.assertFalse(pathlib.Path(crd.COMMAND_FILE).exists())
        self.assertEqual(crd._SUBMIT_ACCEPTED, 0)
        self.assertEqual(crd._SUBMIT_TIMES, [])


class CrdTunnelManagerTest(unittest.TestCase):
    def setUp(self) -> None:
        self.temp_dir = tempfile.TemporaryDirectory()
        self.root = pathlib.Path(self.temp_dir.name)
        self.state_dir = self.root / "state"
        self.state_dir.mkdir()
        self.bin_dir = self.root / "bin"
        self.bin_dir.mkdir()
        self.helper = SERVER.parent / "lib" / "crd-tunnel.sh"
        self.cloudflared = self.bin_dir / "cloudflared"
        self.cloudflared.write_text(
            """#!/usr/bin/env bash
if [[ " $* " == *" run "* ]] && [ -n "${TUNNEL_TOKEN:-}" ]; then
  echo "INF Registered tunnel connection connIndex=0"
  exec sleep 60
fi
if [ "${CLOUDFLARED_MODE:-ok}" = "fail" ]; then
  exit 1
fi
if [[ " $* " == *" --protocol http2 "* ]]; then
  echo "https://http2.trycloudflare.com"
else
  echo "https://quic.trycloudflare.com"
fi
echo "INF Registered tunnel connection connIndex=0"
exec sleep 60
"""
        )
        self.cloudflared.chmod(0o755)
        self.ssh = self.bin_dir / "ssh"
        self.ssh.write_text(
            """#!/usr/bin/env bash
case " $* " in
  *" nokey@localhost.run "*)
    if [ "${FAKE_SSH_LHR_MODE:-ok}" = "fail" ]; then exit 1; fi
    echo "https://abc123.app.lhr.life tunneled with tls termination"
    exec sleep 60
    ;;
  *" a.pinggy.io "*)
    if [ "${FAKE_SSH_PINGGY_MODE:-ok}" = "fail" ]; then exit 1; fi
    if [ -n "${FAKE_SSH_PINGGY_DELAY:-}" ]; then sleep "$FAKE_SSH_PINGGY_DELAY"; fi
    echo "https://jhikx-44-242.run.pinggy-free.link"
    exec sleep 60
    ;;
esac
exit 1
"""
        )
        self.ssh.chmod(0o755)
        self.curl = self.bin_dir / "curl"
        self.curl.write_text(
            """#!/usr/bin/env bash
for arg in "$@"; do
  case "$arg" in
    X-CRD-Token:*) token="${arg#X-CRD-Token: }" ;;
  esac
done
if [ "${token:-}" != "${CRD_WEB_TOKEN:-}" ]; then
  echo "header token salah" >&2
  exit 22
fi
nonce="${MOCK_NONCE:-$CRD_WEB_HEALTH_NONCE}"
printf '{"ok":true,"nonce":"%s"}\n200 0.012' "$nonce"
"""
        )
        self.curl.chmod(0o755)

    def tearDown(self) -> None:
        self.temp_dir.cleanup()

    def run_helper(self, body: str, **extra_env: str) -> subprocess.CompletedProcess[str]:
        env = os.environ.copy()
        env.update(
            {
                "PATH": f"{self.bin_dir}:{env['PATH']}",
                "HELPER": str(self.helper),
                "STATE_DIR": str(self.state_dir),
                "CLOUDFLARED": str(self.cloudflared),
                "PORT": "8787",
                "TOKEN": "test-token",
                "CRD_WEB_TOKEN": "test-token",
                "CRD_WEB_HEALTH_NONCE": "test-nonce",
                "CRD_TUNNEL_TEST_IP": "127.0.0.1",
                "CRD_TUNNEL_PUBLIC_TIMEOUT": "8",
                "CRD_TUNNEL_START_TIMEOUT": "3",
                "CRD_TUNNEL_CF_START_TIMEOUT": "3",
                "CRD_TUNNEL_HTTP_TIMEOUT": "2",
                "CRD_TUNNEL_PROBE_INITIAL": "0.2",
                "CRD_TUNNEL_PROBE_INTERVAL": "0.4",
            }
        )
        env.update(extra_env)
        return subprocess.run(
            ["bash", "-c", 'source "$HELPER"; crd_tunnel_init; trap crd_tunnel_cleanup EXIT; ' + body],
            capture_output=True, text=True, env=env, check=False, timeout=40,
        )

    def test_ensure_public_prefers_localhost_run_tunnel(self) -> None:
        result = self.run_helper(
            'crd_tunnel_ensure_public "" && printf "url=%s provider=%s healthy=%s\\n" '
            '"${CRD_TUNNEL_URLS[0]}" "${CRD_TUNNEL_PROVIDERS[0]}" "${CRD_TUNNEL_HEALTHY[0]}"',
            CRD_TUNNEL_PROVIDERS="localhost.run,pinggy",
            FAKE_SSH_PINGGY_DELAY="0.8",
        )
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
        self.assertIn("url=https://abc123.app.lhr.life provider=localhost.run healthy=true", result.stdout)

    def test_ensure_public_falls_back_to_pinggy_when_lhr_fails(self) -> None:
        result = self.run_helper(
            'crd_tunnel_ensure_public "" && printf "url=%s provider=%s\\n" '
            '"${CRD_TUNNEL_URLS[0]}" "${CRD_TUNNEL_PROVIDERS[0]}"',
            CRD_TUNNEL_PROVIDERS="localhost.run,pinggy",
            FAKE_SSH_LHR_MODE="fail",
        )
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
        self.assertIn("url=https://jhikx-44-242.run.pinggy-free.link provider=pinggy", result.stdout)

    def test_ensure_public_falls_back_to_cloudflare_when_ssh_fails(self) -> None:
        result = self.run_helper(
            'crd_tunnel_ensure_public "" && printf "url=%s provider=%s\\n" '
            '"${CRD_TUNNEL_URLS[0]}" "${CRD_TUNNEL_PROVIDERS[0]}"',
            CRD_TUNNEL_PROVIDERS="localhost.run,pinggy,cloudflare",
            FAKE_SSH_LHR_MODE="fail",
            FAKE_SSH_PINGGY_MODE="fail",
        )
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
        self.assertIn("url=https://quic.trycloudflare.com provider=cloudflare", result.stdout)

    def test_owned_cloudflare_named_tunnel_and_secret_redaction(self) -> None:
        result = self.run_helper(
            'crd_tunnel_ensure_public "" && printf "url=%s provider=%s\\n" '
            '"${CRD_TUNNEL_URLS[0]}" "${CRD_TUNNEL_PROVIDERS[0]}"',
            CRD_TUNNEL_PROVIDERS="cloudflare-named",
            CLOUDFLARE_TUNNEL_TOKEN="rahasia-tunnel-token",
            CLOUDFLARE_TUNNEL_HOSTNAME="crd.example.com",
        )
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
        self.assertIn("url=https://crd.example.com provider=cloudflare-named", result.stdout)
        combined = result.stdout + result.stderr
        for log in self.state_dir.rglob("*.log"):
            combined += log.read_text(errors="replace")
        self.assertNotIn("rahasia-tunnel-token", combined)

    def test_unverified_nonce_never_announced(self) -> None:
        result = self.run_helper(
            'rc=0; crd_tunnel_ensure_public "" || rc=$?; printf "rc=%s urls=%s\\n" '
            '"$rc" "${CRD_TUNNEL_URLS[*]:-}"',
            CRD_TUNNEL_PROVIDERS="localhost.run",
            MOCK_NONCE="wrong-nonce",
            CRD_TUNNEL_PUBLIC_TIMEOUT="2",
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("rc=1 urls=", result.stdout)
        self.assertNotIn("READY", result.stdout)

    def test_cleanup_stops_provider_processes(self) -> None:
        result = self.run_helper(
            'crd_tunnel_ensure_public "" || exit 1; '
            'pid="$(python3 -c \'import json,os;print(next(iter(json.load(open(os.environ["STATE_DIR"]+"/tunnel-pids.json")).values())))\')"; '
            'crd_tunnel_cleanup; sleep 0.4; '
            'if kill -0 "$pid" 2>/dev/null; then echo "still-alive"; exit 1; fi; echo "cleaned"',
            CRD_TUNNEL_PROVIDERS="localhost.run",
        )
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
        self.assertIn("cleaned", result.stdout)
        self.assertNotIn("still-alive", result.stdout)


if __name__ == "__main__":
    unittest.main()
