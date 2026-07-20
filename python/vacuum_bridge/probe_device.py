from __future__ import annotations

import argparse
import json
from pathlib import Path
from typing import Any

import keyring
from miio import Device, DeviceException

from vacuum_bridge.bridge import (
    DEFAULT_LOCAL_SETTINGS_PATH,
    DEFAULT_PROFILE_PATH,
    KEYRING_ACCOUNT,
    KEYRING_SERVICE,
    _load_json,
)


def _adapter_for_model(model: str) -> str | None:
    if model == "dreame.vacuum.p2140p":
        return "dreame-p2140p-miot"

    # These lists come from the installed python-miio adapter classes.  A model
    # absent here must not be guessed from its retail name.
    from miio import DreameVacuum, G1Vacuum, RoborockVacuum, RoidmiVacuumMiot, ViomiVacuum

    adapters = {
        "roborock": RoborockVacuum,
        "dreame": DreameVacuum,
        "viomi": ViomiVacuum,
        "g1": G1Vacuum,
        "roidmi": RoidmiVacuumMiot,
    }
    for name, adapter_type in adapters.items():
        if model in set(getattr(adapter_type, "supported_models", ())):
            return name
    return None


def _safe_text(value: Any) -> str | None:
    if value is None:
        return None
    text = str(value).strip()
    return text or None


def main() -> int:
    parser = argparse.ArgumentParser(description="Run a safe miIO info probe using the protected token")
    parser.add_argument("--write-profile", action="store_true", help="write only verified model/transport/adapter")
    args = parser.parse_args()

    local = _load_json(DEFAULT_LOCAL_SETTINGS_PATH)
    ip = _safe_text(local.get("ip"))
    if not ip:
        raise SystemExit("Vacuum IP is absent from config/local.settings.json")

    token = keyring.get_password(KEYRING_SERVICE, KEYRING_ACCOUNT)
    if not token:
        raise SystemExit("Local token is absent from Windows Credential Manager")

    try:
        info = Device(ip, token).info()
    except DeviceException as error:
        raise SystemExit(f"miIO info failed: {type(error).__name__}") from None

    model = _safe_text(getattr(info, "model", None))
    if not model:
        raise SystemExit("miIO info succeeded but returned no model ID")
    adapter = _adapter_for_model(model)
    is_p2140p = model == "dreame.vacuum.p2140p"
    safe_result = {
        "ip": ip,
        "model": model,
        "firmware": _safe_text(getattr(info, "firmware_version", None)),
        "hardware": _safe_text(getattr(info, "hardware_version", None)),
        "transport": "miio",
        "adapter": adapter,
        "adapterConfirmedBy": (
            "verified local MIoT mapping"
            if is_p2140p
            else "python-miio supported_models" if adapter else None
        ),
    }
    print(json.dumps(safe_result, ensure_ascii=False, indent=2))

    if args.write_profile:
        profile = _load_json(DEFAULT_PROFILE_PATH)
        profile.update(
            {
                "model": model,
                "transport": "miio",
                "adapter": adapter,
                "supportedCapabilities": (
                    ["status", "start", "pause", "dock", "locate"] if is_p2140p else []
                ),
                "discoveryStatus": (
                    "info verified; using repository-tested p2140p MIoT mapping"
                    if is_p2140p
                    else "info verified; capabilities pending"
                ),
            }
        )
        DEFAULT_PROFILE_PATH.write_text(
            json.dumps(profile, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
        )
        print(f"Safe profile updated: {Path(DEFAULT_PROFILE_PATH)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
