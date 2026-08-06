"""Minimal subprocess adapter for dreame.vacuum.p2140p on Termux.

The process receives only a fixed command name. IP and token are loaded from a
strict .env file or inherited environment and are never printed.
"""

from __future__ import annotations

import argparse
import json
import sys
from typing import Any

from vacuum_bridge.termux_config import TermuxConfig, load_termux_config

P2140P_MAPPING = {
    "status": {"siid": 2, "piid": 1},
    "device_fault": {"siid": 2, "piid": 2},
    "mode": {"siid": 2, "piid": 3},
    "battery_level": {"siid": 3, "piid": 1},
    "charging_state": {"siid": 3, "piid": 2},
    "main_brush_left_hours": {"siid": 9, "piid": 1},
    "main_brush_life_percent": {"siid": 9, "piid": 2},
    "side_brush_left_hours": {"siid": 10, "piid": 1},
    "side_brush_life_percent": {"siid": 10, "piid": 2},
    "filter_life_percent": {"siid": 11, "piid": 1},
    "filter_left_hours": {"siid": 11, "piid": 2},
    "cleaning_time_minutes": {"siid": 4, "piid": 2},
    "cleaning_area": {"siid": 4, "piid": 3},
    "start": {"siid": 2, "aiid": 1},
    "stop": {"siid": 2, "aiid": 2},
    "home": {"siid": 3, "aiid": 1},
    "locate": {"siid": 7, "aiid": 1},
}

COMMAND_ACTIONS = {
    "start": "start",
    "pause": "stop",
    "dock": "home",
    "locate": "locate",
}


def _integer(values: dict[str, Any], name: str) -> int | None:
    value = values.get(name)
    return int(value) if value is not None else None


def _status(device: Any, config: TermuxConfig) -> dict[str, Any]:
    rows = device.get_properties_for_mapping(max_properties=10)
    values = {
        row["did"]: row.get("value")
        for row in rows
        if row.get("code") == 0 and row.get("value") is not None
    }
    status_code = int(values.get("status", 0))
    charging_code = int(values.get("charging_state", 0))
    fault_code = int(values.get("device_fault", 0))
    state = {
        1: "sweeping",
        2: "idle",
        3: "paused",
        4: "error",
        5: "returning",
        6: "charging",
        7: "mopping",
    }.get(status_code, f"unknown_{status_code}")
    return {
        "state": state,
        "battery": _integer(values, "battery_level"),
        "is_cleaning": status_code in (1, 7),
        "is_docked": status_code == 6 or charging_code == 1,
        "is_returning": status_code == 5 or charging_code == 5,
        "error": None if fault_code == 0 else f"device_fault_{fault_code}",
        "adapter": config.adapter,
        "model": config.model,
        "mode": {0: "silent", 1: "basic", 2: "strong", 3: "full_speed"}.get(values.get("mode")),
        "charging_state": {1: "charging", 2: "not_charging", 5: "returning"}.get(charging_code),
        "main_brush_life_percent": _integer(values, "main_brush_life_percent"),
        "main_brush_left_hours": _integer(values, "main_brush_left_hours"),
        "side_brush_life_percent": _integer(values, "side_brush_life_percent"),
        "side_brush_left_hours": _integer(values, "side_brush_left_hours"),
        "filter_life_percent": _integer(values, "filter_life_percent"),
        "filter_left_hours": _integer(values, "filter_left_hours"),
        "cleaning_time_minutes": _integer(values, "cleaning_time_minutes"),
        "cleaning_area": _integer(values, "cleaning_area"),
    }


def execute(command: str) -> dict[str, Any]:
    config = load_termux_config()
    if command == "validate":
        return {
            "ok": True,
            "configured": True,
            "model": config.model,
            "adapter": config.adapter,
            "timeout_seconds": config.timeout_seconds,
        }

    from miio import MiotDevice

    device = MiotDevice(
        config.ip,
        config.token,
        model=config.model,
        mapping=P2140P_MAPPING,
        timeout=config.timeout_seconds,
    )
    if command == "status":
        return {"ok": True, "status": _status(device, config)}
    action = COMMAND_ACTIONS[command]
    device.call_action(action)
    return {"ok": True, "operation": command}


def main() -> int:
    parser = argparse.ArgumentParser(description="Termux Xiaomi vacuum LAN adapter")
    parser.add_argument("command", choices=("validate", "status", "start", "pause", "dock", "locate"))
    arguments = parser.parse_args()
    try:
        result = execute(arguments.command)
        print(json.dumps(result, ensure_ascii=False, separators=(",", ":")))
        return 0
    except ValueError as error:
        print(json.dumps({"ok": False, "error_code": "invalid_config", "detail": str(error)}))
        return 2
    except TimeoutError:
        print(json.dumps({"ok": False, "error_code": "device_timeout", "detail": "Vacuum operation timed out"}))
        return 3
    except Exception as error:  # python-miio exposes multiple transport exception types
        print(
            json.dumps(
                {
                    "ok": False,
                    "error_code": "device_unavailable",
                    "detail": f"Vacuum is temporarily unavailable ({type(error).__name__})",
                }
            )
        )
        return 4


if __name__ == "__main__":
    raise SystemExit(main())
