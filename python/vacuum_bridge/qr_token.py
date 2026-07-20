"""Retrieve one owned vacuum LAN token through Xiaomi's QR login.

Authentication and encrypted Xiaomi API calls reuse the MIT-licensed
PiotrMachowski/Xiaomi-cloud-tokens-extractor implementation pinned by the
PowerShell launcher.  This wrapper deliberately suppresses its device/token
printing and writes only the selected LAN token to Windows Credential Manager.
"""

from __future__ import annotations

import importlib
import json
import logging
import os
import sys
from pathlib import Path
from typing import Any

import keyring

from vacuum_bridge.bridge import (
    DEFAULT_LOCAL_SETTINGS_PATH,
    KEYRING_ACCOUNT,
    KEYRING_SERVICE,
    _load_json,
)

ROOT = Path(__file__).resolve().parents[2]
EXTRACTOR_ROOT = ROOT / "work" / "xiaomi-token-extractor"
QR_PATH = ROOT / "work" / "xiaomi-login-qr.png"
VACUUM_MARKERS = ("vacuum", "sweeper", "robot", "mop")


def _load_extractor() -> Any:
    if not (EXTRACTOR_ROOT / "token_extractor.py").exists():
        raise SystemExit("Pinned Xiaomi token extractor source is absent; run the QR launcher script")
    sys.path.insert(0, str(EXTRACTOR_ROOT))
    original_argv = sys.argv
    try:
        # The upstream module parses argv during import.  Never pass credentials.
        sys.argv = ["token_extractor.py", "--log_level", "CRITICAL"]
        module = importlib.import_module("token_extractor")
    finally:
        sys.argv = original_argv
        sys.path.pop(0)
    module._LOGGER.disabled = True
    logging.getLogger("token_extractor").disabled = True
    return module


def _valid_token(value: Any) -> str | None:
    token = str(value or "").strip().lower()
    if len(token) == 32 and all(character in "0123456789abcdef" for character in token):
        return token
    return None


def _device_summary(device: dict[str, Any], server: str) -> dict[str, str | None]:
    return {
        "server": server,
        "name": str(device.get("name") or "") or None,
        "model": str(device.get("model") or "") or None,
        "ip": str(device.get("localip") or "") or None,
        "mac": str(device.get("mac") or "") or None,
    }


def _collect_devices(connector: Any, servers: list[str]) -> list[tuple[str, dict[str, Any]]]:
    collected: list[tuple[str, dict[str, Any]]] = []
    seen: set[tuple[str, str]] = set()
    for server in servers:
        homes_response = connector.get_homes(server)
        count_response = connector.get_dev_cnt(server)
        homes: list[tuple[Any, Any]] = []
        try:
            for home in homes_response["result"]["homelist"]:
                homes.append((home["id"], connector.userId))
        except (KeyError, TypeError):
            pass
        try:
            for home in count_response["result"]["share"]["share_family"]:
                homes.append((home["home_id"], home["home_owner"]))
        except (KeyError, TypeError):
            pass

        for home_id, owner_id in homes:
            response = connector.get_devices(server, home_id, owner_id)
            try:
                devices = response["result"]["device_info"] or []
            except (KeyError, TypeError):
                continue
            for device in devices:
                unique = (server, str(device.get("did") or device.get("mac") or device.get("localip")))
                if unique in seen:
                    continue
                seen.add(unique)
                collected.append((server, device))
    return collected


def main() -> int:
    extractor = _load_extractor()
    connector = extractor.QrCodeXiaomiCloudConnector()
    if not connector.login_step_1():
        raise SystemExit("Unable to request Xiaomi QR login")
    response = connector._session.get(connector._qr_image_url, timeout=20)
    response.raise_for_status()
    QR_PATH.parent.mkdir(parents=True, exist_ok=True)
    QR_PATH.write_bytes(response.content)
    os.startfile(QR_PATH)  # noqa: S606 - opens the generated image with its registered local viewer
    print("Scan the displayed QR code with the official Xiaomi Home app and approve login.")
    if not connector.login_step_3() or not connector.login_step_4():
        raise SystemExit("QR login was not approved or timed out")

    local_ip = str(_load_json(DEFAULT_LOCAL_SETTINGS_PATH).get("ip") or "")
    all_devices = _collect_devices(connector, list(extractor.SERVERS))
    ip_matches = [(server, device) for server, device in all_devices if str(device.get("localip") or "") == local_ip]
    vacuum_matches = [
        (server, device)
        for server, device in all_devices
        if any(
            marker in f"{device.get('model', '')} {device.get('name', '')}".lower()
            for marker in VACUUM_MARKERS
        )
    ]
    candidates = ip_matches or vacuum_matches
    candidates = [(server, device) for server, device in candidates if _valid_token(device.get("token"))]
    groups: dict[tuple[str, str, str], list[tuple[str, dict[str, Any]]]] = {}
    for server, device in candidates:
        identity = (
            str(device.get("mac") or "").lower(),
            str(device.get("localip") or ""),
            str(device.get("model") or ""),
        )
        groups.setdefault(identity, []).append((server, device))
    safe = []
    for records in groups.values():
        summary = _device_summary(records[0][1], ",".join(sorted({record[0] for record in records})))
        safe.append(summary)
    print("Safe candidates (tokens/account identifiers hidden):")
    print(json.dumps(safe, ensure_ascii=False, indent=2))
    if len(groups) != 1:
        raise SystemExit(f"Expected exactly one owned vacuum candidate, found {len(groups)}; nothing stored")

    records = next(iter(groups.values()))
    tokens = {_valid_token(device.get("token")) for _, device in records}
    tokens.discard(None)
    if len(tokens) != 1:
        raise SystemExit("Regional records disagree on the LAN token; nothing stored")
    token = next(iter(tokens))
    keyring.set_password(KEYRING_SERVICE, KEYRING_ACCOUNT, token)
    print("One LAN token stored in Windows Credential Manager; token was not printed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
