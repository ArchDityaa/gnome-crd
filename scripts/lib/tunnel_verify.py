#!/usr/bin/env python3
"""Verifikasi publik tunnel: resolusi DNS + HTTPS + penanda konten.

Modul ini dipakai tunnel-manager.py. Semua pemeriksaan dilakukan dari luar
(http ke endpoint /api/health) dan tidak pernah menganggap HTTP 200 saja
sebagai bukti: body harus JSON dengan nonce per-run yang cocok, sehingga
halaman perantara/interstitial provider tidak lolos.
"""

from __future__ import annotations

import hmac
import json
import os
import random
import re
import socket
import struct
import subprocess
from urllib.parse import urlsplit

AUTHORITATIVE_NS = ("kevin.ns.cloudflare.com", "marjory.ns.cloudflare.com")
AUTHORITATIVE_FALLBACK_IPS = ("108.162.193.191", "173.245.58.193")
PUBLIC_RESOLVERS = ("1.1.1.1", "8.8.8.8", "9.9.9.9")
DNS_TIMEOUT = 2.0
HOST_RE = re.compile(
    r"^(?=.{1,253}$)(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+"
    r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$"
)


def _build_query(name: str) -> tuple[int, bytes]:
    tid = random.randint(0, 0xFFFF)
    labels = name.rstrip(".").split(".")
    qname = b"".join(bytes([len(label)]) + label.encode("ascii") for label in labels) + b"\x00"
    header = struct.pack("!HHHHHH", tid, 0x0100, 1, 0, 0, 0)
    return tid, header + qname + struct.pack("!HH", 1, 1)


def _skip_name(data: bytes, offset: int) -> int:
    while offset < len(data):
        length = data[offset]
        if length == 0:
            return offset + 1
        if length & 0xC0 == 0xC0:
            return offset + 2
        offset += 1 + length
    raise ValueError("nama terpotong")


def _parse_response(data: bytes, tid: int) -> str | None:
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
            offset = _skip_name(data, offset) + 4
        for _ in range(ancount):
            offset = _skip_name(data, offset)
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


def query_ipv4(host: str, server_ip: str, timeout: float = DNS_TIMEOUT) -> str | None:
    tid, packet = _build_query(host)
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.settimeout(timeout)
    try:
        sock.sendto(packet, (server_ip, 53))
        data, _ = sock.recvfrom(4096)
    except OSError:
        return None
    finally:
        sock.close()
    return _parse_response(data, tid)


def _authoritative_nameserver_ips() -> list[str]:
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
        ips.extend(AUTHORITATIVE_FALLBACK_IPS)
    return ips


def resolve_ipv4(host: str) -> str | None:
    override = os.environ.get("CRD_TUNNEL_TEST_IP", "").strip()
    if override:
        return override
    host = host.strip().lower().rstrip(".")
    if not host or not HOST_RE.match(host):
        return None
    if host.endswith(".trycloudflare.com"):
        for server_ip in _authoritative_nameserver_ips():
            ip = query_ipv4(host, server_ip)
            if ip:
                return ip
        return None
    for server_ip in PUBLIC_RESOLVERS:
        ip = query_ipv4(host, server_ip)
        if ip:
            return ip
    try:
        infos = socket.getaddrinfo(host, 443, socket.AF_INET, socket.SOCK_STREAM)
    except OSError:
        return None
    for info in infos:
        ip = info[4][0]
        if ip:
            return ip
    return None


def probe_tunnel(base_url: str, token: str, nonce: str, timeout: float | None = None) -> tuple[bool, int | None, str]:
    """Kembalikan (ok, latency_ms, error)."""
    if timeout is None:
        try:
            timeout = float(os.environ.get("CRD_TUNNEL_HTTP_TIMEOUT", "6"))
        except ValueError:
            timeout = 6.0
    try:
        parts = urlsplit(base_url)
    except ValueError:
        return False, None, "URL tidak valid"
    if parts.scheme != "https" or not parts.hostname:
        return False, None, "URL harus https"
    if parts.query or parts.fragment:
        return False, None, "URL tidak valid"
    host = parts.hostname.lower()
    if not HOST_RE.match(host) or not nonce:
        return False, None, "host/nonce tidak valid"
    ip = resolve_ipv4(host)
    if not ip:
        return False, None, "DNS publik belum tersedia"
    url = base_url.rstrip("/") + "/api/health"
    cmd = [
        "curl", "--silent", "--show-error",
        "--max-time", str(timeout),
        "--connect-timeout", str(min(4.0, timeout)),
        "--resolve", f"{host}:443:{ip}",
        "--header", f"X-CRD-Token: {token}",
        "--write-out", "\n%{http_code} %{time_total}",
        url,
    ]
    try:
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout + 4, check=False)
    except (OSError, subprocess.TimeoutExpired) as exc:
        return False, None, f"probe gagal: {type(exc).__name__}"
    if proc.returncode != 0:
        detail = (proc.stderr or "").strip().splitlines()
        msg = detail[-1] if detail else f"curl exit {proc.returncode}"
        if token:
            msg = msg.replace(token, "<token>")
        return False, None, msg[:200]
    out = (proc.stdout or "").rstrip("\n")
    if "\n" not in out:
        return False, None, "respons probe kosong"
    body, meta = out.rsplit("\n", 1)
    meta_parts = meta.strip().split()
    if len(meta_parts) != 2:
        return False, None, "format respons probe tidak dikenal"
    code, elapsed = meta_parts
    if code != "200":
        return False, None, f"HTTP {code}"
    try:
        payload = json.loads(body)
    except ValueError:
        return False, None, "halaman perantara provider terdeteksi (bukan JSON)"
    if not isinstance(payload, dict) or payload.get("ok") is not True:
        return False, None, "respons health tidak valid"
    got = payload.get("nonce")
    if not isinstance(got, str) or not hmac.compare_digest(got, nonce):
        return False, None, "nonce health tidak cocok"
    try:
        latency = int(round(float(elapsed) * 1000))
    except ValueError:
        latency = None
    return True, latency, ""
