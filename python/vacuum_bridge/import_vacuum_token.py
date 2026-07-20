"""Import one vacuum token from a process environment variable into WinVault."""

from __future__ import annotations

import os
import re

import keyring


SERVICE = "XiaomiVacuumMcp"
ACCOUNT = "vacuum-token"
ENV_NAME = "XIAOMI_VACUUM_IMPORT_TOKEN"


def main() -> int:
    token = os.environ.pop(ENV_NAME, "").strip()
    if not re.fullmatch(r"[0-9a-fA-F]{32}", token):
        raise SystemExit("Vacuum token must be exactly 32 hexadecimal characters.")
    keyring.set_password(SERVICE, ACCOUNT, token.lower())
    stored = keyring.get_password(SERVICE, ACCOUNT)
    if stored != token.lower():
        raise SystemExit("Windows Credential Manager round-trip verification failed.")
    print("Vacuum token stored in Windows Credential Manager.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
