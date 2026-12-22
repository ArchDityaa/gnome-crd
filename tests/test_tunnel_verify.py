import importlib.util
import os
import pathlib
import sys
import tempfile
import unittest
from types import SimpleNamespace
from unittest import mock

ROOT = pathlib.Path(__file__).resolve().parents[1]
LIB = ROOT / "scripts" / "lib"


def load_module(name: str, path: pathlib.Path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


verify = load_module("tunnel_verify", LIB / "tunnel_verify.py")
manager_mod = load_module("tunnel_manager", LIB / "tunnel-manager.py")


class TunnelVerifyTest(unittest.TestCase):
    def test_resolve_override_for_tests(self) -> None:
        with mock.patch.dict(os.environ, {"CRD_TUNNEL_TEST_IP": "203.0.113.7"}):
            self.assertEqual(verify.resolve_ipv4("anything.example.com"), "203.0.113.7")

    def test_probe_accepts_matching_nonce_and_sends_header(self) -> None:
        result = SimpleNamespace(
            returncode=0,
            stdout='{"ok":true,"nonce":"nonce-abc"}\n200 0.156\n',
            stderr="",
        )
        with mock.patch.dict(os.environ, {"CRD_TUNNEL_TEST_IP": "127.0.0.1"}), \
                mock.patch.object(verify.subprocess, "run", return_value=result) as run:
            ok, latency, error = verify.probe_tunnel("https://abc.app.lhr.life", "secret-token", "nonce-abc")
        self.assertTrue(ok)
        self.assertEqual(latency, 156)
        self.assertEqual(error, "")
        cmd = run.call_args.args[0]
        self.assertIn("--resolve", cmd)
        self.assertIn("abc.app.lhr.life:443:127.0.0.1", cmd)
        self.assertIn("X-CRD-Token: secret-token", cmd)
        self.assertTrue(cmd[-1] == "https://abc.app.lhr.life/api/health")

    def test_probe_rejects_interstitial_page(self) -> None:
        result = SimpleNamespace(returncode=0, stdout="<html>alert</html>\n200 0.2", stderr="")
        with mock.patch.dict(os.environ, {"CRD_TUNNEL_TEST_IP": "127.0.0.1"}), \
                mock.patch.object(verify.subprocess, "run", return_value=result):
            ok, latency, error = verify.probe_tunnel("https://abc.app.lhr.life", "tok", "nonce")
        self.assertFalse(ok)
        self.assertIsNone(latency)
        self.assertIn("perantara", error)

    def test_probe_rejects_wrong_nonce_and_http_error(self) -> None:
        cases = [
            (SimpleNamespace(returncode=0, stdout='{"ok":true,"nonce":"other"}\n200 0.1', stderr=""),
             "nonce"),
            (SimpleNamespace(returncode=0, stdout='{"ok":true,"nonce":"nonce"}\n403 0.1', stderr=""),
             "HTTP 403"),
            (SimpleNamespace(returncode=0, stdout="", stderr=""),
             "kosong"),
            (SimpleNamespace(returncode=28, stdout="", stderr="timed out\ncurl: (28)"), "curl: (28)"),
        ]
        for result, expected in cases:
            with self.subTest(expected=expected), \
                    mock.patch.dict(os.environ, {"CRD_TUNNEL_TEST_IP": "127.0.0.1"}), \
                    mock.patch.object(verify.subprocess, "run", return_value=result):
                ok, _, error = verify.probe_tunnel("https://abc.app.lhr.life", "tok", "nonce")
                self.assertFalse(ok)
                self.assertIn(expected, error)

    def test_probe_rejects_invalid_url_or_missing_nonce(self) -> None:
        self.assertFalse(verify.probe_tunnel("http://abc.app.lhr.life", "tok", "nonce")[0])
        self.assertFalse(verify.probe_tunnel("https://abc.app.lhr.life/#token", "tok", "nonce")[0])
        self.assertFalse(verify.probe_tunnel("https://abc.app.lhr.life", "tok", "")[0])
        self.assertFalse(verify.probe_tunnel("https://bad host", "tok", "nonce")[0])

    def test_hostname_regex_requires_valid_dns_labels(self) -> None:
        for host in (
            "abc.app.lhr.life",
            "crd.example.com",
            "xn--bcher-kva.example",
            "a-b.c-d.ts.net",
        ):
            with self.subTest(valid=host):
                self.assertIsNotNone(verify.HOST_RE.fullmatch(host))
        for host in (
            "",
            "localhost",
            "bad..host",
            ".example.com",
            "-bad.example.com",
            "bad-.example.com",
            "bad_host.example.com",
            "example.com.",
        ):
            with self.subTest(invalid=host):
                self.assertIsNone(verify.HOST_RE.fullmatch(host))


class ManagerSelectionTest(unittest.TestCase):
    def setUp(self) -> None:
        self.temp_dir = tempfile.TemporaryDirectory()
        self.manager = manager_mod.TunnelManager(self.temp_dir.name, 8787, "/nonexistent/cloudflared")

    def tearDown(self) -> None:
        self.temp_dir.cleanup()

    def test_build_providers_aliases_and_missing_owned_credentials(self) -> None:
        env = {
            "CRD_TUNNEL_PROVIDERS": "owned,lhr,pinggy",
            "CLOUDFLARE_TUNNEL_TOKEN": "tok",
            "CLOUDFLARE_TUNNEL_HOSTNAME": "https://CRD.example.com/",
        }
        with mock.patch.dict(os.environ, env, clear=False), \
                mock.patch.object(manager_mod.shutil, "which", return_value="/usr/bin/ssh"):
            providers = manager_mod.build_providers(self.manager)
        self.assertEqual([p.name for p in providers], ["cloudflare-named", "localhost.run", "pinggy"])
        self.assertEqual(providers[0].hostname, "crd.example.com")
        with mock.patch.dict(os.environ, {"CRD_TUNNEL_PROVIDERS": "owned", "CLOUDFLARE_TUNNEL_TOKEN": "tok"},
                             clear=False), \
                mock.patch.dict(os.environ, {"CLOUDFLARE_TUNNEL_HOSTNAME": "", "CRD_TUNNEL_HOSTNAME": ""}):
            self.assertEqual(manager_mod.build_providers(self.manager), [])
        with mock.patch.dict(os.environ, {
            "CRD_TUNNEL_PROVIDERS": "cloudflare-named",
            "CLOUDFLARE_TUNNEL_TOKEN": "tok",
            "CLOUDFLARE_TUNNEL_HOSTNAME": "bad..example.com",
            "CRD_TUNNEL_HOSTNAME": "",
        }, clear=False):
            self.assertEqual(manager_mod.build_providers(self.manager), [])

    def test_primary_priority_and_failover(self) -> None:
        class FakeProvider:
            def __init__(self, state):
                self.state = state

        m = self.manager
        m.providers = [
            FakeProvider(manager_mod.ProviderState("cloudflare", 40)),
            FakeProvider(manager_mod.ProviderState("pinggy", 30)),
            FakeProvider(manager_mod.ProviderState("localhost.run", 20)),
        ]
        urls = {
            "cloudflare": "https://a.trycloudflare.com",
            "pinggy": "https://b.run.pinggy-free.link",
            "localhost.run": "https://c.app.lhr.life",
        }
        for provider in m.providers:
            m.provider_ready(provider.state, urls[provider.state.name])
            m.probe_update(provider.state, provider.state.url, True, 10, "")
        self.assertEqual(m.primary.name, "localhost.run")
        self.assertEqual(m.primary_url, urls["localhost.run"])
        self.assertIn(urls["localhost.run"], m.signature)
        self.assertIn(urls["pinggy"], m.signature)

        lhr = next(p.state for p in m.providers if p.state.name == "localhost.run")
        m.probe_update(lhr, lhr.url, False, None, "timeout")
        self.assertEqual(m.primary.name, "localhost.run")
        m.probe_update(lhr, lhr.url, False, None, "timeout")
        self.assertEqual(m.primary.name, "pinggy")
        self.assertEqual(m.primary_url, urls["pinggy"])
        m.probe_update(lhr, lhr.url, True, 12, "")
        self.assertEqual(m.primary.name, "localhost.run")


if __name__ == "__main__":
    unittest.main()
