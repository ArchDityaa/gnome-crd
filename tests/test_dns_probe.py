"""Unit test untuk probe DNS otoritatif quick tunnel.

Jalankan: python3 -m unittest discover -s tests -v
"""

from __future__ import annotations

import importlib.util
import pathlib
import struct
import unittest

PROBE = pathlib.Path(__file__).resolve().parents[1] / "scripts" / "lib" / "dns-probe.py"
SPEC = importlib.util.spec_from_file_location("dns_probe", PROBE)
assert SPEC and SPEC.loader
probe = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(probe)


def make_response(tid: int, flags: int = 0x8180, ip: bytes | None = b"\x01\x02\x03\x04") -> bytes:
    question = b"\x04test\x05local\x00" + struct.pack("!HH", 1, 1)
    header = struct.pack("!HHHHHH", tid, flags, 1, 1 if ip else 0, 0, 0)
    answer = b""
    if ip:
        answer = b"\xc0\x0c" + struct.pack("!HHIH", 1, 1, 60, 4) + ip
    return header + question + answer


class DnsProbeTest(unittest.TestCase):
    def test_build_query_encodes_labels(self) -> None:
        tid, packet = probe.build_query("abc-def.trycloudflare.com")
        self.assertEqual(struct.unpack("!H", packet[:2])[0], tid)
        self.assertIn(b"\x07abc-def\rtrycloudflare\x03com\x00", packet)

    def test_parses_a_record(self) -> None:
        response = make_response(0x1234)
        self.assertEqual(probe.parse_response(response, 0x1234), "1.2.3.4")

    def test_rejects_nxdomain(self) -> None:
        response = make_response(0x1234, flags=0x8183, ip=None)
        self.assertIsNone(probe.parse_response(response, 0x1234))

    def test_rejects_wrong_transaction_id(self) -> None:
        response = make_response(0x1234)
        self.assertIsNone(probe.parse_response(response, 0x9999))

    def test_rejects_truncated_packet(self) -> None:
        self.assertIsNone(probe.parse_response(b"\x00\x01", 1))


if __name__ == "__main__":
    unittest.main()
