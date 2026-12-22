#!/usr/bin/env python3
"""Cek apakah hostname quick tunnel sudah terbit di DNS otoritatif Cloudflare.

Pemakaian: dns-probe.py <hostname>

Mencetak IPv4 pertama lalu keluar 0 bila record A sudah ada, keluar 1 bila
belum. Sengaja TIDAK memakai resolver sistem untuk <hostname> agar jawaban
NXDOMAIN dini tidak tersimpan di cache resolver (negative caching).
"""

from __future__ import annotations

import random
import socket
import struct
import sys

AUTHORITATIVE_NS = ("kevin.ns.cloudflare.com", "marjory.ns.cloudflare.com")
FALLBACK_NS_IPS = ("108.162.193.191", "173.245.58.193")
DNS_TIMEOUT = 3


def build_query(name: str) -> tuple[int, bytes]:
    tid = random.randint(0, 0xFFFF)
    labels = name.rstrip(".").split(".")
    qname = b"".join(bytes([len(label)]) + label.encode("ascii") for label in labels)
    qname += b"\x00"
    header = struct.pack("!HHHHHH", tid, 0x0100, 1, 0, 0, 0)
    return tid, header + qname + struct.pack("!HH", 1, 1)


def skip_name(data: bytes, offset: int) -> int:
    while offset < len(data):
        length = data[offset]
        if length == 0:
            return offset + 1
        if length & 0xC0 == 0xC0:
            return offset + 2
        offset += 1 + length
    raise ValueError("nama terpotong")


def parse_response(data: bytes, tid: int) -> str | None:
    if len(data) < 12:
        return None
    rid, flags, qdcount, ancount, _, _ = struct.unpack("!HHHHHH", data[:12])
    if rid != tid or not flags & 0x8000:
        return None
    if flags & 0x000F or ancount == 0:
        return None
    try:
        offset = 12
        for _ in range(qdcount):
            offset = skip_name(data, offset) + 4
        for _ in range(ancount):
            offset = skip_name(data, offset)
            if offset + 10 > len(data):
                return None
            rtype, rclass, _ttl, rdlength = struct.unpack("!HHIH", data[offset:offset + 10])
            offset += 10
            rdata = data[offset:offset + rdlength]
            if rtype == 1 and rclass == 1 and rdlength == 4 and len(rdata) == 4:
                return socket.inet_ntoa(rdata)
            offset += rdlength
    except (IndexError, ValueError, struct.error):
        return None
    return None


def nameserver_ips() -> list[str]:
    ips: list[str] = []
    for name in AUTHORITATIVE_NS:
        try:
            infos = socket.getaddrinfo(name, 53, socket.AF_INET, socket.SOCK_DGRAM)
        except OSError:
            continue
        for info in infos:
            ip = info[4][0]
            if ip not in ips:
                ips.append(ip)
    if not ips:
        ips.extend(FALLBACK_NS_IPS)
    return ips


def query_ipv4(host: str, server_ip: str) -> str | None:
    tid, packet = build_query(host)
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.settimeout(DNS_TIMEOUT)
    try:
        sock.sendto(packet, (server_ip, 53))
        data, _ = sock.recvfrom(4096)
    except OSError:
        return None
    finally:
        sock.close()
    return parse_response(data, tid)


def main() -> int:
    if len(sys.argv) != 2:
        print(f"pemakaian: {sys.argv[0]} <hostname>", file=sys.stderr)
        return 2
    host = sys.argv[1].strip().lower().rstrip(".")
    try:
        host.encode("ascii")
    except UnicodeEncodeError:
        return 2
    if not host or ".." in host or any(c in host for c in "/ @:\t\r\n"):
        return 2
    for server_ip in nameserver_ips():
        ip = query_ipv4(host, server_ip)
        if ip:
            print(ip)
            return 0
    return 1


if __name__ == "__main__":
    sys.exit(main())
