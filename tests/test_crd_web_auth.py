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


if __name__ == "__main__":
    unittest.main()
