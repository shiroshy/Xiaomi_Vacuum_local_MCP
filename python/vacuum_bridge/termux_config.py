"""Strict, secret-safe Termux configuration loader."""

from __future__ import annotations

import ipaddress
import os
from dataclasses import dataclass
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DEFAULT_ENV_PATH = ROOT / ".env"
ALLOWED_NAMES = {
    "XIAOMI_VACUUM_IP",
    "XIAOMI_VACUUM_TOKEN",
    "XIAOMI_VACUUM_TIMEOUT_SECONDS",
}
LAN_NETWORKS = tuple(
    ipaddress.ip_network(network)
    for network in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")
)


@dataclass(frozen=True)
class TermuxConfig:
    ip: str
    token: str
    timeout_seconds: int
    model: str = "dreame.vacuum.p2140p"
    adapter: str = "dreame-p2140p-miot"


def _parse_env_file(path: Path) -> dict[str, str]:
    if not path.is_file():
        if os.environ.get("XIAOMI_VACUUM_IP") and os.environ.get("XIAOMI_VACUUM_TOKEN"):
            return {}
        raise ValueError(f"Configuration file is missing: {path}")
    values: dict[str, str] = {}
    for number, raw_line in enumerate(path.read_text(encoding="utf-8").splitlines(), start=1):
        line = raw_line.strip()
        if not line or line.startswith("#"):
            continue
        if "=" not in line:
            raise ValueError(f"Invalid .env syntax on line {number}")
        name, value = (part.strip() for part in line.split("=", 1))
        if name not in ALLOWED_NAMES:
            raise ValueError(f"Unknown .env key: {name}")
        if name in values:
            raise ValueError(f"Duplicate .env key: {name}")
        if len(value) >= 2 and value[0] == value[-1] and value[0] in ("'", '"'):
            value = value[1:-1]
        values[name] = value
    return values


def load_termux_config(path: Path | None = None) -> TermuxConfig:
    file_values = _parse_env_file(path or DEFAULT_ENV_PATH)

    def get(name: str, default: str = "") -> str:
        return os.environ.get(name, file_values.get(name, default)).strip()

    raw_ip = get("XIAOMI_VACUUM_IP")
    try:
        address = ipaddress.ip_address(raw_ip)
    except ValueError as error:
        raise ValueError("XIAOMI_VACUUM_IP must be a valid IP address") from error
    if address.version != 4 or not any(address in network for network in LAN_NETWORKS):
        raise ValueError("XIAOMI_VACUUM_IP must be an RFC1918 private IPv4 LAN address")

    token = get("XIAOMI_VACUUM_TOKEN").lower()
    if len(token) != 32 or any(character not in "0123456789abcdef" for character in token):
        raise ValueError("XIAOMI_VACUUM_TOKEN must be exactly 32 hexadecimal characters")

    try:
        timeout = int(get("XIAOMI_VACUUM_TIMEOUT_SECONDS", "12"))
    except ValueError as error:
        raise ValueError("XIAOMI_VACUUM_TIMEOUT_SECONDS must be an integer") from error
    if not 3 <= timeout <= 60:
        raise ValueError("XIAOMI_VACUUM_TIMEOUT_SECONDS must be between 3 and 60")

    return TermuxConfig(ip=str(address), token=token, timeout_seconds=timeout)
