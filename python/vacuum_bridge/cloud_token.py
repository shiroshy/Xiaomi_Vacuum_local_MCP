"""Interactively obtain one owned device token and store it in Windows Credential Manager.

The Xiaomi account password is read with echo disabled, remains only in this process,
and is never printed or persisted.
"""

from __future__ import annotations

import getpass
import sys

import keyring
from miio.cloud import CloudException, CloudInterface

from vacuum_bridge.bridge import KEYRING_ACCOUNT, KEYRING_SERVICE

VACUUM_MODEL_MARKERS = ("vacuum", "sweeper", "robot")


def main() -> int:
    print("Xiaomi Cloud is used once only to retrieve the owned device's LAN token.")
    username = input("Xiaomi account (email/phone/account ID): ").strip()
    password = getpass.getpass("Xiaomi password (input hidden, not stored): ")
    try:
        devices = list(CloudInterface(username=username, password=password).get_devices().values())
    except CloudException as error:
        print(f"Login/device query failed: {error}", file=sys.stderr)
        print("If Xiaomi requested CAPTCHA or 2FA, complete it in the official Xiaomi app and retry.", file=sys.stderr)
        return 2
    finally:
        password = ""

    candidates = [
        device
        for device in devices
        if not device.parent_id
        and any(marker in device.model.lower() for marker in VACUUM_MODEL_MARKERS)
    ]
    if not candidates:
        print("No vacuum-like devices were returned by the account.", file=sys.stderr)
        return 3

    print("Vacuum candidates (tokens and account identifiers are hidden):")
    for index, device in enumerate(candidates, start=1):
        print(
            f"  {index}. name={device.name!r} model={device.model} "
            f"local_ip={device.ip or '<unknown>'} mac={device.mac or '<unknown>'} "
            f"regions={','.join(device.locale)}"
        )

    if len(candidates) == 1:
        selected = candidates[0]
    else:
        raw = input("Select exactly one vacuum number: ").strip()
        try:
            selected = candidates[int(raw) - 1]
        except (ValueError, IndexError):
            print("Invalid selection; nothing was stored.", file=sys.stderr)
            return 4

    token = selected.token.strip().lower()
    if len(token) != 32 or any(character not in "0123456789abcdef" for character in token):
        print("Cloud returned no valid 32-character LAN token; nothing was stored.", file=sys.stderr)
        return 5

    keyring.set_password(KEYRING_SERVICE, KEYRING_ACCOUNT, token)
    print(f"Stored token for model={selected.model} in Windows Credential Manager.")
    print("The password was not stored. The token was not printed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
