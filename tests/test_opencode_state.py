"""Unit test untuk persistensi state OpenCode Cinnamon 26.

Menguji jalur yang tidak selalu terlihat di satu run live:
- restore latest sukses, fallback latest -> previous (checksum mismatch,
  passphrase salah, latest hilang), belum ada snapshot, dan keduanya rusak;
- sync penuh ke repo git lokal (mode --final), eksklusi runtime/log/catalog,
  backup SQLite online, retensi previous, dan skip saat state tidak berubah;
- mode --loop: delay awal sebelum sync pertama + retry cepat setelah gagal.

Jalankan: python3 -m unittest discover -s tests -v
"""

from __future__ import annotations

import hashlib
import json
import os
import pathlib
import shutil
import sqlite3
import subprocess
import tarfile
import tempfile
import threading
import time
import unittest
import urllib.parse
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ROOT = pathlib.Path(__file__).resolve().parents[1]
RESTORE = ROOT / "scripts" / "cinnamon" / "07-restore-opencode-state.sh"
SYNC = ROOT / "scripts" / "cinnamon" / "21-sync-opencode-state.sh"
REPO = "test/backup"
PASSPHRASE = "test-passphrase"


def run(cmd, *, env=None, cwd=None, check=True):
    proc = subprocess.run(
        cmd, cwd=cwd, env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
    )
    if check and proc.returncode != 0:
        raise AssertionError(
            f"perintah gagal ({proc.returncode}): {cmd}\n"
            f"stdout:\n{proc.stdout.decode(errors='replace')}\n"
            f"stderr:\n{proc.stderr.decode(errors='replace')}"
        )
    return proc


def write_file(path: pathlib.Path, content: str | bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    if isinstance(content, str):
        path.write_text(content)
    else:
        path.write_bytes(content)


def create_sqlite(path: pathlib.Path, value: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    con = sqlite3.connect(path)
    try:
        con.execute("CREATE TABLE items (value TEXT)")
        con.execute("INSERT INTO items VALUES (?)", (value,))
        con.commit()
    finally:
        con.close()


def sqlite_value(path: pathlib.Path) -> str:
    con = sqlite3.connect(path)
    try:
        check = con.execute("PRAGMA integrity_check").fetchone()
        assert check and check[0] == "ok", check
        return con.execute("SELECT value FROM items").fetchone()[0]
    finally:
        con.close()


def build_snapshot(work: pathlib.Path, *, passphrase: str, snapshot_id: str,
                   marker: str) -> tuple[bytes, str]:
    stage = work / f"stage-{uuid.uuid4().hex}"
    home = stage / "home"
    write_file(home / ".config/opencode/opencode.json", f'{{"marker":"{marker}"}}\n')
    write_file(home / ".config/opencode/auth.json", '{"token":"secret"}\n')
    write_file(home / ".local/share/opencode/opencode.db", f"db-{marker}\n")
    write_file(home / ".local/state/opencode/model.json", f'{{"model":"{marker}"}}\n')
    write_file(home / ".9router/jwt-secret", f"jwt-{marker}\n")
    write_file(home / ".9router/auth/cli-secret", f"cli-{marker}\n")
    write_file(home / ".9router/machine-id", f"machine-{marker}\n")
    write_file(stage / "meta/manifest.txt",
               f"SCHEMA=1\nSNAPSHOT_ID={snapshot_id}\n")
    write_file(stage / "repo-wip/status.txt", " M file.txt\n")
    write_file(stage / "repo-wip/changes.patch", f"diff-{marker}\n")
    write_file(stage / "repo-wip/README.txt", "wip\n")

    bundle = work / f"{stage.name}.tar.gz"
    with tarfile.open(bundle, "w:gz") as tar:
        for name in ("home", "meta", "repo-wip"):
            tar.add(stage / name, arcname=name)

    enc = work / f"{stage.name}.enc"
    env = {**os.environ, "SESSION_STATE_PASSPHRASE": passphrase}
    run([
        "openssl", "enc", "-aes-256-cbc", "-salt", "-pbkdf2",
        "-iter", "200000", "-in", str(bundle), "-out", str(enc),
        "-pass", "env:SESSION_STATE_PASSPHRASE",
    ], env=env)
    digest = hashlib.sha256(enc.read_bytes()).hexdigest()
    sha_text = f"{digest}  opencode-state-latest.tar.gz.enc\n"
    return enc.read_bytes(), sha_text


class _BaseHandler(BaseHTTPRequestHandler):
    def log_message(self, *args):  # noqa: D401 - senyapkan log test
        return

    def _send(self, code: int, body: bytes = b"") -> None:
        self.send_response(code)
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if body:
            self.wfile.write(body)


class StaticContentsServer:
    def __init__(self, files: dict[str, bytes]):
        self.files = files
        self.requests: list[str] = []
        owner = self

        class Handler(_BaseHandler):
            def do_GET(self):  # noqa: N802
                parsed = urllib.parse.urlsplit(self.path)
                prefix = f"/repos/{REPO}/contents/"
                owner.requests.append(parsed.path)
                if not parsed.path.startswith(prefix):
                    self._send(404)
                    return
                name = parsed.path[len(prefix):]
                data = owner.files.get(name)
                if data is None:
                    self._send(404)
                    return
                self._send(200, data)

        self.httpd = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.thread = threading.Thread(target=self.httpd.serve_forever, daemon=True)
        self.thread.start()

    @property
    def base(self) -> str:
        return f"http://127.0.0.1:{self.httpd.server_address[1]}"

    def close(self) -> None:
        self.httpd.shutdown()
        self.httpd.server_close()
        self.thread.join(timeout=5)


class DynamicGitServer:
    """GitHub API tiruan yang membaca isi branch state dari bare repo lokal."""

    def __init__(self, bare: pathlib.Path, *, fail_ref_requests: int = 0):
        self.bare = bare
        self.fail_ref_requests = fail_ref_requests
        self.ref_times: list[float] = []
        self.lock = threading.Lock()
        owner = self

        class Handler(_BaseHandler):
            def do_GET(self):  # noqa: N802
                parsed = urllib.parse.urlsplit(self.path)
                ref_path = f"/repos/{REPO}/git/ref/heads/state"
                if parsed.path == ref_path:
                    with owner.lock:
                        owner.ref_times.append(time.monotonic())
                        fail = owner.fail_ref_requests > 0
                        if fail:
                            owner.fail_ref_requests -= 1
                    if fail:
                        self._send(500, b'{"message":"transient"}')
                        return
                    proc = run(
                        ["git", "-C", str(owner.bare), "rev-parse", "--verify",
                         "refs/heads/state"], check=False,
                    )
                    if proc.returncode != 0:
                        self._send(404)
                        return
                    sha = proc.stdout.decode().strip()
                    body = json.dumps({"ref": "refs/heads/state",
                                       "object": {"sha": sha}}).encode()
                    self._send(200, body)
                    return
                prefix = f"/repos/{REPO}/contents/"
                if parsed.path.startswith(prefix):
                    name = urllib.parse.unquote(parsed.path[len(prefix):])
                    proc = run(
                        ["git", "-C", str(owner.bare), "show",
                         f"refs/heads/state:{name}"], check=False,
                    )
                    if proc.returncode != 0:
                        self._send(404)
                        return
                    self._send(200, proc.stdout)
                    return
                self._send(404)

        self.httpd = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.thread = threading.Thread(target=self.httpd.serve_forever, daemon=True)
        self.thread.start()

    @property
    def base(self) -> str:
        return f"http://127.0.0.1:{self.httpd.server_address[1]}"

    def close(self) -> None:
        self.httpd.shutdown()
        self.httpd.server_close()
        self.thread.join(timeout=5)


class RestoreTest(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = pathlib.Path(tempfile.mkdtemp(prefix="oc-restore-test-"))
        self.addCleanup(shutil.rmtree, self.tmp, ignore_errors=True)
        self.home = self.tmp / "home"
        self.home.mkdir()
        self.tmpdir = self.tmp / "tmp"
        self.tmpdir.mkdir()
        self.server = None

    def tearDown(self) -> None:
        if self.server is not None:
            self.server.close()

    def run_restore(self, *, passphrase: str = PASSPHRASE,
                    with_secrets: bool = True,
                    extra_env: dict[str, str] | None = None):
        env = os.environ.copy()
        env.update({
            "HOME": str(self.home),
            "OPENCODE_STATE_HOME": str(self.home),
            "OPENCODE_STATE_ALLOW_RUNNING": "1",
            "OPENCODE_STATE_API_BASE": self.server.base,
            "OPENCODE_STATE_REPO": REPO,
            "TMPDIR": str(self.tmpdir),
        })
        if with_secrets:
            env["SESSION_BACKUP_TOKEN"] = "test-token"
            env["SESSION_STATE_PASSPHRASE"] = passphrase
        else:
            env.pop("SESSION_BACKUP_TOKEN", None)
            env.pop("SESSION_STATE_PASSPHRASE", None)
        if extra_env:
            env.update(extra_env)
        return subprocess.run(
            ["bash", str(RESTORE)], env=env, text=True,
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=60,
        )

    def assert_restored_marker(self, marker: str) -> None:
        cfg = self.home / ".config/opencode/opencode.json"
        self.assertEqual(cfg.read_text(), f'{{"marker":"{marker}"}}\n')
        self.assertEqual(oct(cfg.stat().st_mode & 0o777), "0o600")
        auth = self.home / ".config/opencode/auth.json"
        self.assertEqual(oct(auth.stat().st_mode & 0o777), "0o600")
        jwt = self.home / ".9router/jwt-secret"
        self.assertEqual(jwt.read_text(), f"jwt-{marker}\n")
        self.assertEqual(oct(jwt.stat().st_mode & 0o777), "0o600")
        model = self.home / ".local/state/opencode/model.json"
        self.assertEqual(model.read_text(), f'{{"model":"{marker}"}}\n')
        wip_dirs = list((self.home / "restore").glob("repo-wip-*"))
        self.assertTrue(wip_dirs)
        self.assertTrue((wip_dirs[0] / "changes.patch").is_file())
        # repo-wip diekstrak terpisah dan tidak diterapkan otomatis.
        self.assertFalse((self.home / ".config/opencode/opencode.json").read_text()
                         .startswith("diff-"))

    def test_restore_latest_success(self) -> None:
        latest_enc, latest_sha = build_snapshot(
            self.tmp, passphrase=PASSPHRASE, snapshot_id="20261225-000001",
            marker="latest",
        )
        self.server = StaticContentsServer({
            "opencode-state-latest.tar.gz.enc": latest_enc,
            "opencode-state-latest.tar.gz.enc.sha256": latest_sha.encode(),
        })
        res = self.run_restore()
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn("Restore state OpenCode berhasil (latest", res.stdout)
        self.assert_restored_marker("latest")
        wip = self.home / "restore/repo-wip-20261225-000001"
        self.assertTrue((wip / "changes.patch").is_file())

    def test_restore_falls_back_to_previous_on_checksum_mismatch(self) -> None:
        latest_enc, _ = build_snapshot(
            self.tmp, passphrase=PASSPHRASE, snapshot_id="20261225-000002",
            marker="latest",
        )
        prev_enc, prev_sha = build_snapshot(
            self.tmp, passphrase=PASSPHRASE, snapshot_id="20261225-000001",
            marker="previous",
        )
        bad_sha = ("0" * 64 + "  opencode-state-latest.tar.gz.enc\n").encode()
        self.server = StaticContentsServer({
            "opencode-state-latest.tar.gz.enc": latest_enc,
            "opencode-state-latest.tar.gz.enc.sha256": bad_sha,
            "opencode-state-previous.tar.gz.enc": prev_enc,
            "opencode-state-previous.tar.gz.enc.sha256": prev_sha.encode(),
        })
        res = self.run_restore()
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn("Checksum snapshot latest tidak cocok", res.stdout)
        self.assertIn("berhasil (previous", res.stdout)
        self.assert_restored_marker("previous")

    def test_restore_falls_back_to_previous_on_wrong_passphrase(self) -> None:
        latest_enc, latest_sha = build_snapshot(
            self.tmp, passphrase="different-pass", snapshot_id="20261225-000002",
            marker="latest",
        )
        prev_enc, prev_sha = build_snapshot(
            self.tmp, passphrase=PASSPHRASE, snapshot_id="20261225-000001",
            marker="previous",
        )
        self.server = StaticContentsServer({
            "opencode-state-latest.tar.gz.enc": latest_enc,
            "opencode-state-latest.tar.gz.enc.sha256": latest_sha.encode(),
            "opencode-state-previous.tar.gz.enc": prev_enc,
            "opencode-state-previous.tar.gz.enc.sha256": prev_sha.encode(),
        })
        res = self.run_restore()
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn("Dekripsi snapshot latest gagal", res.stdout)
        self.assertIn("berhasil (previous", res.stdout)
        self.assert_restored_marker("previous")

    def test_restore_uses_previous_when_latest_missing(self) -> None:
        prev_enc, prev_sha = build_snapshot(
            self.tmp, passphrase=PASSPHRASE, snapshot_id="20261225-000001",
            marker="previous",
        )
        self.server = StaticContentsServer({
            "opencode-state-previous.tar.gz.enc": prev_enc,
            "opencode-state-previous.tar.gz.enc.sha256": prev_sha.encode(),
        })
        res = self.run_restore()
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn("Snapshot latest belum ada", res.stdout)
        self.assertIn("berhasil (previous", res.stdout)
        self.assert_restored_marker("previous")

    def test_restore_without_snapshot_starts_fresh(self) -> None:
        self.server = StaticContentsServer({})
        res = self.run_restore()
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn("Belum ada snapshot state OpenCode", res.stdout)
        self.assertFalse((self.home / ".config/opencode").exists())

    def test_restore_both_broken_warns_and_continues(self) -> None:
        bad_sha = ("f" * 64 + "  opencode-state-latest.tar.gz.enc\n").encode()
        enc, _ = build_snapshot(
            self.tmp, passphrase=PASSPHRASE, snapshot_id="20261225-000001",
            marker="x",
        )
        self.server = StaticContentsServer({
            "opencode-state-latest.tar.gz.enc": enc,
            "opencode-state-latest.tar.gz.enc.sha256": bad_sha,
            "opencode-state-previous.tar.gz.enc": enc,
            "opencode-state-previous.tar.gz.enc.sha256": bad_sha,
        })
        res = self.run_restore()
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn("::warning::Restore state OpenCode gagal", res.stdout)
        self.assertFalse((self.home / ".config/opencode").exists())

    def test_restore_skips_without_secrets(self) -> None:
        self.server = StaticContentsServer({})
        res = self.run_restore(with_secrets=False)
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn("Restore state OpenCode dilewati", res.stdout)
        self.assertEqual(self.server.requests, [])


class SyncTest(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = pathlib.Path(tempfile.mkdtemp(prefix="oc-sync-test-"))
        self.addCleanup(shutil.rmtree, self.tmp, ignore_errors=True)
        self.home = self.tmp / "home"
        self.home.mkdir()
        self.tmpdir = self.tmp / "tmp"
        self.tmpdir.mkdir()
        self.source_repo = self.tmp / "repo"
        self.bare = self.tmp / "backup.git"
        self._prepare_home()
        self._prepare_repos()
        self.server = DynamicGitServer(self.bare)
        self.addCleanup(self._close_server)

    def _close_server(self) -> None:
        if self.server is not None:
            self.server.close()
            self.server = None

    def _prepare_home(self) -> None:
        h = self.home
        create_sqlite(h / ".local/share/opencode/opencode.db", "session-1")
        write_file(h / ".local/share/opencode/opencode.db-wal", "wal")
        write_file(h / ".local/share/opencode/log/opencode.log", "log")
        write_file(h / ".local/share/opencode/snapshot/abc/snap", "snapshot-state")
        write_file(h / ".config/opencode/opencode.json", '{"cfg":1}\n')
        write_file(h / ".config/opencode/auth.json", '{"auth":1}\n')
        write_file(h / ".config/opencode/service.json", "runtime-service")
        write_file(h / ".local/state/opencode/model.json", '{"model":"m"}\n')
        write_file(h / ".local/state/opencode/service.json", "runtime-service")
        write_file(h / ".local/state/opencode/pty/pty1", "pty")
        write_file(h / ".9router/auth/cli-secret", "cli-secret\n")
        write_file(h / ".9router/jwt-secret", "jwt-secret\n")
        write_file(h / ".9router/machine-id", "machine-id\n")
        create_sqlite(h / ".9router/db/data.sqlite", "router-1")
        write_file(h / ".9router/db/data.sqlite-wal", "wal")
        write_file(h / ".9router/db/backups/old.sqlite", "old-backup")
        write_file(h / ".9router/runtime/node_modules/pkg/index.js", "runtime")
        write_file(h / ".9router/logs/mitm/out.log", "log")
        write_file(h / ".9router/model-catalog.json", "catalog")
        write_file(h / ".9router/model-catalog-raw.json", "catalog-raw")
        write_file(h / ".9router/launcher.pid", "12345")

    def _prepare_repos(self) -> None:
        self.source_repo.mkdir()
        run(["git", "init", "-q"], cwd=self.source_repo)
        run(["git", "config", "user.name", "Test"], cwd=self.source_repo)
        run(["git", "config", "user.email", "test@example.com"], cwd=self.source_repo)
        write_file(self.source_repo / "file.txt", "base\n")
        run(["git", "add", "file.txt"], cwd=self.source_repo)
        run(["git", "commit", "-q", "-m", "init"], cwd=self.source_repo)
        write_file(self.source_repo / "file.txt", "base\nchanged\n")
        write_file(self.source_repo / "untracked.txt", "untracked\n")

        run(["git", "init", "--bare", "-q", str(self.bare)])

    def base_env(self, extra: dict[str, str] | None = None) -> dict[str, str]:
        env = os.environ.copy()
        env.update({
            "HOME": str(self.home),
            "OPENCODE_STATE_HOME": str(self.home),
            "OPENCODE_STATE_REPO": REPO,
            "OPENCODE_STATE_API_BASE": self.server.base,
            "OPENCODE_STATE_GIT_URL": self.bare.as_uri(),
            "OPENCODE_STATE_REPO_DIR": str(self.source_repo),
            "OPENCODE_STATE_LAST_FP_FILE": str(self.tmp / "last.sha"),
            "SESSION_BACKUP_TOKEN": "test-token",
            "SESSION_STATE_PASSPHRASE": PASSPHRASE,
            "TMPDIR": str(self.tmpdir),
        })
        if extra:
            env.update(extra)
        return env

    def git_show(self, name: str) -> bytes:
        return run(["git", "-C", str(self.bare), "show", f"refs/heads/state:{name}"]).stdout

    def state_files(self) -> list[str]:
        out = run(["git", "-C", str(self.bare), "ls-tree", "-r", "--name-only",
                   "refs/heads/state"]).stdout.decode()
        return sorted(line for line in out.splitlines() if line)

    def branch_sha(self) -> str | None:
        proc = run(["git", "-C", str(self.bare), "rev-parse", "--verify",
                    "refs/heads/state"], check=False)
        return proc.stdout.decode().strip() if proc.returncode == 0 else None

    def decrypt_latest(self, dest: pathlib.Path) -> list[str]:
        enc = self.tmp / f"download-{uuid.uuid4().hex}.enc"
        enc.write_bytes(self.git_show("opencode-state-latest.tar.gz.enc"))
        archive = dest.with_suffix(".tar.gz")
        run([
            "openssl", "enc", "-d", "-aes-256-cbc", "-pbkdf2",
            "-iter", "200000", "-in", str(enc), "-out", str(archive),
            "-pass", "env:SESSION_STATE_PASSPHRASE",
        ], env={**os.environ, "SESSION_STATE_PASSPHRASE": PASSPHRASE})
        with tarfile.open(archive, "r:gz") as tar:
            names = tar.getnames()
            tar.extractall(dest, filter="data")
        return names

    def test_final_sync_excludes_runtime_and_keeps_previous(self) -> None:
        res = subprocess.run(["bash", str(SYNC), "--final"], env=self.base_env(),
                             text=True, stdout=subprocess.PIPE,
                             stderr=subprocess.PIPE, timeout=90)
        self.assertEqual(res.returncode, 0, res.stderr + res.stdout)
        self.assertIn("Final sync state OpenCode", res.stdout)
        self.assertIn("Sync state OpenCode selesai", res.stdout)
        self.assertEqual(self.state_files(), [
            "opencode-state-latest.tar.gz.enc",
            "opencode-state-latest.tar.gz.enc.sha256",
        ])

        out_dir = self.tmp / "extract-1"
        out_dir.mkdir()
        names = self.decrypt_latest(out_dir)
        joined = "\n".join(names)
        for expected in (
            "home/.local/share/opencode/opencode.db",
            "home/.local/share/opencode/snapshot/abc/snap",
            "home/.config/opencode/opencode.json",
            "home/.config/opencode/auth.json",
            "home/.local/state/opencode/model.json",
            "home/.9router/auth/cli-secret",
            "home/.9router/jwt-secret",
            "home/.9router/machine-id",
            "home/.9router/db/data.sqlite",
            "meta/manifest.txt",
            "repo-wip/changes.patch",
            "repo-wip/status.txt",
            "repo-wip/README.txt",
            "repo-wip/untracked.tar.gz",
        ):
            self.assertIn(expected, names)
        for excluded in (
            "home/.9router/runtime",
            "home/.9router/logs",
            "home/.9router/model-catalog.json",
            "home/.9router/model-catalog-raw.json",
            "home/.9router/launcher.pid",
            "home/.9router/db/backups",
            "home/.local/share/opencode/log",
            "home/.local/share/opencode/opencode.db-wal",
            "home/.local/share/opencode/opencode.db-shm",
            "home/.config/opencode/service.json",
            "home/.local/state/opencode/service.json",
            "home/.local/state/opencode/pty",
        ):
            self.assertNotIn(excluded, joined)

        self.assertEqual(sqlite_value(out_dir / "home/.local/share/opencode/opencode.db"),
                         "session-1")
        self.assertEqual(sqlite_value(out_dir / "home/.9router/db/data.sqlite"),
                         "router-1")
        patch = (out_dir / "repo-wip/changes.patch").read_text()
        self.assertIn("diff --git a/file.txt b/file.txt", patch)
        self.assertIn("+changed", patch)

        first_sha = self.branch_sha()
        old_latest_bytes = self.git_show("opencode-state-latest.tar.gz.enc")
        old_latest_hash = hashlib.sha256(old_latest_bytes).hexdigest()
        # State berubah -> upload baru; previous harus berisi latest lama.
        write_file(self.home / ".local/state/opencode/model.json", '{"model":"m2"}\n')
        res2 = subprocess.run(["bash", str(SYNC), "--final"], env=self.base_env(),
                              text=True, stdout=subprocess.PIPE,
                              stderr=subprocess.PIPE, timeout=90)
        self.assertEqual(res2.returncode, 0, res2.stderr + res2.stdout)
        self.assertNotEqual(self.branch_sha(), first_sha)
        self.assertEqual(self.state_files(), [
            "opencode-state-latest.tar.gz.enc",
            "opencode-state-latest.tar.gz.enc.sha256",
            "opencode-state-previous.tar.gz.enc",
            "opencode-state-previous.tar.gz.enc.sha256",
        ])
        prev_sha_text = self.git_show(
            "opencode-state-previous.tar.gz.enc.sha256").decode()
        self.assertEqual(prev_sha_text,
                         f"{old_latest_hash}  opencode-state-previous.tar.gz.enc\n")
        self.assertEqual(self.git_show("opencode-state-previous.tar.gz.enc"),
                         old_latest_bytes)
        new_latest_bytes = self.git_show("opencode-state-latest.tar.gz.enc")
        self.assertNotEqual(new_latest_bytes, old_latest_bytes)
        new_latest_sha_text = self.git_show(
            "opencode-state-latest.tar.gz.enc.sha256").decode()
        self.assertEqual(
            new_latest_sha_text,
            f"{hashlib.sha256(new_latest_bytes).hexdigest()}  "
            "opencode-state-latest.tar.gz.enc\n",
        )

    def test_sync_skips_upload_when_state_unchanged(self) -> None:
        env = self.base_env()
        res1 = subprocess.run(["bash", str(SYNC)], env=env, text=True,
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                              timeout=90)
        self.assertEqual(res1.returncode, 0, res1.stderr + res1.stdout)
        sha1 = self.branch_sha()
        res2 = subprocess.run(["bash", str(SYNC), "--final"], env=env, text=True,
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                              timeout=90)
        self.assertEqual(res2.returncode, 0, res2.stderr + res2.stdout)
        self.assertIn("State OpenCode sama dengan sync terakhir", res2.stdout)
        self.assertEqual(self.branch_sha(), sha1)

    def test_sync_without_secrets_skips(self) -> None:
        env = self.base_env()
        env.pop("SESSION_BACKUP_TOKEN", None)
        env.pop("SESSION_STATE_PASSPHRASE", None)
        res = subprocess.run(["bash", str(SYNC), "--once"], env=env, text=True,
                             stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                             timeout=30)
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn("Sync state OpenCode dilewati", res.stdout)
        self.assertIsNone(self.branch_sha())

    def test_loop_initial_delay_and_fast_retry(self) -> None:
        # Server gagal 1x untuk ref check; loop harus retry setelah
        # RETRY_DELAY, bukan menunggu INTERVAL penuh.
        self.server.close()
        self.server = DynamicGitServer(self.bare, fail_ref_requests=1)
        env = self.base_env({
            "OPENCODE_SYNC_INTERVAL": "10",
            "OPENCODE_SYNC_INITIAL_DELAY": "1",
            "OPENCODE_SYNC_RETRY_DELAY": "1",
        })
        t0 = time.monotonic()
        proc = subprocess.Popen(["bash", str(SYNC), "--loop"], env=env,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                text=True)
        try:
            deadline = t0 + 8
            while time.monotonic() < deadline and self.branch_sha() is None:
                time.sleep(0.1)
            self.assertIsNotNone(self.branch_sha(),
                                 "loop tidak berhasil sync setelah retry")
            with self.server.lock:
                times = list(self.server.ref_times)
            self.assertGreaterEqual(len(times), 2, times)
            self.assertGreaterEqual(times[0] - t0, 0.6,
                                    "initial delay tidak dihormati")
            self.assertLess(times[1] - times[0], 5.0,
                            "retry tampak menunggu interval penuh")
        finally:
            proc.terminate()
            try:
                out, _ = proc.communicate(timeout=5)
            except subprocess.TimeoutExpired:
                proc.kill()
                out, _ = proc.communicate(timeout=5)
        self.assertEqual(proc.returncode, 0, out)


if __name__ == "__main__":
    unittest.main()
