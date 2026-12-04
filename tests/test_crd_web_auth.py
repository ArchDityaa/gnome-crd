"""Unit test untuk validasi perintah form otorisasi CRD.

Jalankan: python3 -m unittest discover -s tests -v
"""

from __future__ import annotations

import importlib.util
import pathlib
import unittest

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


if __name__ == "__main__":
    unittest.main()
