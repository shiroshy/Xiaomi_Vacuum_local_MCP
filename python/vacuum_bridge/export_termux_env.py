"""Export the existing WinVault token into a Termux-compatible .env file.

The token is transferred in-process and is never printed or passed as a
command-line argument.
"""

from __future__ import annotations

import argparse
import ipaddress
import json
import os
import tempfile
from pathlib import Path

import keyring

KEYRING_SERVICE = "XiaomiVacuumMcp"
KEYRING_ACCOUNT = "vacuum-token"
LAN_NETWORKS = tuple(
    ipaddress.ip_network(network)
    for network in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")
)


def export_termux_env(config_path: Path, output_path: Path) -> None:
    config = json.loads(config_path.read_text(encoding="utf-8-sig"))
    raw_ip = str(config.get("ip", "")).strip()
    try:
        address = ipaddress.ip_address(raw_ip)
    except ValueError as error:
        raise ValueError("Local settings do not contain a valid vacuum IP") from error
    if address.version != 4 or not any(address in network for network in LAN_NETWORKS):
        raise ValueError("Vacuum IP must be an RFC1918 private IPv4 address")

    token = keyring.get_password(KEYRING_SERVICE, KEYRING_ACCOUNT)
    if not token or len(token) != 32 or any(character not in "0123456789abcdefABCDEF" for character in token):
        raise ValueError("A valid Xiaomi token is absent from Windows Credential Manager")

    output_path.parent.mkdir(parents=True, exist_ok=True)
    descriptor, temporary_name = tempfile.mkstemp(prefix=".termux-env-", dir=output_path.parent, text=True)
    temporary_path = Path(temporary_name)
    try:
        with os.fdopen(descriptor, "w", encoding="utf-8", newline="\n") as stream:
            stream.write(f"XIAOMI_VACUUM_IP={address}\n")
            stream.write(f"XIAOMI_VACUUM_TOKEN={token.lower()}\n")
            stream.write("XIAOMI_VACUUM_TIMEOUT_SECONDS=12\n")
        os.chmod(temporary_path, 0o600)
        os.replace(temporary_path, output_path)
        os.chmod(output_path, 0o600)
    finally:
        temporary_path.unlink(missing_ok=True)


def main() -> int:
    parser = argparse.ArgumentParser(description="Export protected Xiaomi settings for Termux")
    parser.add_argument("--config", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    arguments = parser.parse_args()
    try:
        export_termux_env(arguments.config.resolve(), arguments.output.resolve())
    except (OSError, ValueError, json.JSONDecodeError) as error:
        print(f"Export failed: {error}")
        return 1
    print("Termux .env created from protected Windows storage; secret values were not displayed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
