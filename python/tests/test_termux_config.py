from __future__ import annotations

import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from vacuum_bridge.termux_config import load_termux_config


class TermuxConfigTests(unittest.TestCase):
    def write_env(self, text: str) -> Path:
        temporary = tempfile.NamedTemporaryFile("w", encoding="utf-8", delete=False)
        temporary.write(text)
        temporary.close()
        self.addCleanup(Path(temporary.name).unlink, missing_ok=True)
        return Path(temporary.name)

    @patch.dict(os.environ, {}, clear=True)
    def test_loads_valid_private_lan_configuration(self) -> None:
        path = self.write_env(
            "XIAOMI_VACUUM_IP=192.168.1.77\n"
            "XIAOMI_VACUUM_TOKEN=0123456789abcdef0123456789abcdef\n"
            "XIAOMI_VACUUM_TIMEOUT_SECONDS=18\n"
        )
        config = load_termux_config(path)
        self.assertEqual("192.168.1.77", config.ip)
        self.assertEqual(18, config.timeout_seconds)
        self.assertEqual("dreame.vacuum.p2140p", config.model)

    @patch.dict(
        os.environ,
        {
            "XIAOMI_VACUUM_IP": "10.0.0.9",
            "XIAOMI_VACUUM_TOKEN": "fedcba9876543210fedcba9876543210",
        },
        clear=True,
    )
    def test_environment_can_be_used_without_dotenv(self) -> None:
        config = load_termux_config(Path("missing.env"))
        self.assertEqual("10.0.0.9", config.ip)

    @patch.dict(os.environ, {}, clear=True)
    def test_rejects_bad_token_without_echoing_it(self) -> None:
        path = self.write_env("XIAOMI_VACUUM_IP=192.168.1.77\nXIAOMI_VACUUM_TOKEN=secret-value\n")
        with self.assertRaisesRegex(ValueError, "32 hexadecimal") as context:
            load_termux_config(path)
        self.assertNotIn("secret-value", str(context.exception))

    @patch.dict(os.environ, {}, clear=True)
    def test_rejects_public_ip(self) -> None:
        path = self.write_env(
            "XIAOMI_VACUUM_IP=8.8.8.8\n"
            "XIAOMI_VACUUM_TOKEN=0123456789abcdef0123456789abcdef\n"
        )
        with self.assertRaisesRegex(ValueError, "private IPv4"):
            load_termux_config(path)

    @patch.dict(os.environ, {}, clear=True)
    def test_rejects_unknown_key(self) -> None:
        path = self.write_env(
            "XIAOMI_VACUUM_IP=192.168.1.77\n"
            "XIAOMI_VACUUM_TOKEN=0123456789abcdef0123456789abcdef\n"
            "UNSUPPORTED=value\n"
        )
        with self.assertRaisesRegex(ValueError, "Unknown .env key"):
            load_termux_config(path)


if __name__ == "__main__":
    unittest.main()
