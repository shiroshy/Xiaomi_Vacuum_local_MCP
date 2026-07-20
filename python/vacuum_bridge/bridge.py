from __future__ import annotations

import argparse
import asyncio
import getpass
import ipaddress
import json
import logging
import os
from contextlib import asynccontextmanager
from dataclasses import dataclass
from enum import Enum
from pathlib import Path
from typing import Any, Callable

import keyring
from fastapi import FastAPI, HTTPException
from fastapi.responses import JSONResponse
from pydantic import BaseModel, ConfigDict, Field
from starlette.exceptions import HTTPException as StarletteHTTPException

LOGGER = logging.getLogger("xiaomi_vacuum_bridge")
KEYRING_SERVICE = "XiaomiVacuumMcp"
KEYRING_ACCOUNT = "vacuum-token"
ROOT = Path(__file__).resolve().parents[2]
DEFAULT_PROFILE_PATH = ROOT / "config" / "vacuum-profile.json"
DEFAULT_LOCAL_SETTINGS_PATH = ROOT / "config" / "local.settings.json"


class Capability(str, Enum):
    STATUS = "status"
    START = "start"
    PAUSE = "pause"
    DOCK = "dock"
    LOCATE = "locate"


class HealthResponse(BaseModel):
    model_config = ConfigDict(extra="forbid")
    status: str
    configured: bool
    adapter: str | None = None
    model: str | None = None


class StatusResponse(BaseModel):
    model_config = ConfigDict(extra="forbid")
    state: str
    battery: int | None = Field(default=None, ge=0, le=100)
    is_cleaning: bool
    is_docked: bool
    is_returning: bool
    error: str | None = None
    adapter: str
    model: str
    mode: str | None = None
    charging_state: str | None = None
    main_brush_life_percent: int | None = Field(default=None, ge=0, le=100)
    main_brush_left_hours: int | None = Field(default=None, ge=0)
    side_brush_life_percent: int | None = Field(default=None, ge=0, le=100)
    side_brush_left_hours: int | None = Field(default=None, ge=0)
    filter_life_percent: int | None = Field(default=None, ge=0, le=100)
    filter_left_hours: int | None = Field(default=None, ge=0)
    cleaning_time_minutes: int | None = Field(default=None, ge=0)
    cleaning_area: int | None = Field(default=None, ge=0)


class OperationResponse(BaseModel):
    model_config = ConfigDict(extra="forbid")
    success: bool
    operation: str
    message: str


@dataclass(frozen=True)
class BridgeSettings:
    ip: str | None
    model: str | None
    adapter: str | None
    capabilities: frozenset[Capability]
    operation_timeout: float = 12.0
    fake: bool = False

    @property
    def configured(self) -> bool:
        return self.fake or bool(self.ip and self.model and self.adapter)


def _load_json(path: Path) -> dict[str, Any]:
    if not path.exists():
        return {}
    with path.open("r", encoding="utf-8") as handle:
        value = json.load(handle)
    if not isinstance(value, dict):
        raise ValueError(f"Expected a JSON object in {path}")
    return value


def load_settings() -> BridgeSettings:
    profile_path = Path(os.environ.get("XIAOMI_VACUUM_PROFILE", DEFAULT_PROFILE_PATH))
    local_path = Path(os.environ.get("XIAOMI_VACUUM_LOCAL_SETTINGS", DEFAULT_LOCAL_SETTINGS_PATH))
    profile = _load_json(profile_path)
    local = _load_json(local_path)
    fake = os.environ.get("XIAOMI_VACUUM_FAKE", "0") == "1"

    raw_ip = os.environ.get("XIAOMI_VACUUM_IP") or local.get("ip")
    if raw_ip:
        address = ipaddress.ip_address(str(raw_ip))
        if not address.is_private:
            raise ValueError("Vacuum IP must be a private LAN address")
        raw_ip = str(address)

    raw_capabilities = profile.get("supportedCapabilities", [])
    capabilities = frozenset(Capability(value) for value in raw_capabilities)
    if fake and not capabilities:
        capabilities = frozenset(Capability)

    timeout = float(os.environ.get("XIAOMI_VACUUM_TIMEOUT", "12"))
    if not 1 <= timeout <= 60:
        raise ValueError("XIAOMI_VACUUM_TIMEOUT must be between 1 and 60 seconds")

    return BridgeSettings(
        ip=raw_ip,
        model=profile.get("model") if profile.get("model") not in (None, "unknown") else None,
        adapter=profile.get("adapter") if profile.get("adapter") not in (None, "unknown") else None,
        capabilities=capabilities,
        operation_timeout=timeout,
        fake=fake,
    )


def _enum_text(value: Any) -> str:
    if value is None:
        return "unknown"
    name = getattr(value, "name", None)
    return str(name if name is not None else value).lower()


def _safe_attr(value: Any, *names: str) -> Any:
    for name in names:
        try:
            candidate = getattr(value, name)
            return candidate() if callable(candidate) else candidate
        except (AttributeError, KeyError, TypeError, ValueError):
            continue
    return None


class PythonMiioAdapter:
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

    def __init__(self, settings: BridgeSettings, token: str):
        if not settings.ip or not settings.model or not settings.adapter:
            raise ValueError("Vacuum profile is incomplete")
        self.settings = settings
        self.device = self._create_device(settings, token)

    @staticmethod
    def _create_device(settings: BridgeSettings, token: str) -> Any:
        adapter = settings.adapter.lower()
        if adapter == "roborock":
            from miio import RoborockVacuum

            return RoborockVacuum(settings.ip, token, model=settings.model)
        if adapter == "dreame":
            from miio import DreameVacuum

            return DreameVacuum(settings.ip, token, model=settings.model)
        if adapter == "viomi":
            from miio import ViomiVacuum

            return ViomiVacuum(settings.ip, token, model=settings.model)
        if adapter == "g1":
            from miio import G1Vacuum

            return G1Vacuum(settings.ip, token, model=settings.model)
        if adapter == "roidmi":
            from miio import RoidmiVacuumMiot

            return RoidmiVacuumMiot(settings.ip, token, model=settings.model)
        if adapter == "dreame-p2140p-miot" and settings.model == "dreame.vacuum.p2140p":
            from miio import MiotDevice

            return MiotDevice(
                settings.ip,
                token,
                model=settings.model,
                mapping=PythonMiioAdapter.P2140P_MAPPING,
            )
        raise ValueError(f"Unsupported adapter: {settings.adapter}")

    def status(self) -> StatusResponse:
        if self.settings.adapter.lower() == "dreame-p2140p-miot":
            return self._p2140p_status()
        raw = self.device.status()
        state = _enum_text(_safe_attr(raw, "state", "device_status", "operating_mode"))
        battery_value = _safe_attr(raw, "battery", "battery_level")
        battery = int(battery_value) if battery_value is not None else None
        error_value = _safe_attr(raw, "error", "device_fault", "error_code")
        error = _enum_text(error_value) if error_value not in (None, 0, "0", "no error") else None
        cleaning_markers = ("clean", "sweep", "mop", "spot", "zone")
        docked_markers = ("charging", "charger", "docked", "full")
        returning_markers = ("return", "homing", "go_home")
        return StatusResponse(
            state=state,
            battery=battery,
            is_cleaning=any(marker in state for marker in cleaning_markers),
            is_docked=any(marker in state for marker in docked_markers),
            is_returning=any(marker in state for marker in returning_markers),
            error=error,
            adapter=self.settings.adapter,
            model=self.settings.model,
        )

    def _p2140p_status(self) -> StatusResponse:
        rows = self.device.get_properties_for_mapping(max_properties=10)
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
        mode = {0: "silent", 1: "basic", 2: "strong", 3: "full_speed"}.get(values.get("mode"))
        charging_state = {1: "charging", 2: "not_charging", 5: "returning"}.get(charging_code)

        def integer(name: str) -> int | None:
            value = values.get(name)
            return int(value) if value is not None else None

        return StatusResponse(
            state=state,
            battery=integer("battery_level"),
            is_cleaning=status_code in (1, 7),
            is_docked=status_code == 6 or charging_code == 1,
            is_returning=status_code == 5 or charging_code == 5,
            error=None if fault_code == 0 else f"device_fault_{fault_code}",
            adapter=self.settings.adapter,
            model=self.settings.model,
            mode=mode,
            charging_state=charging_state,
            main_brush_life_percent=integer("main_brush_life_percent"),
            main_brush_left_hours=integer("main_brush_left_hours"),
            side_brush_life_percent=integer("side_brush_life_percent"),
            side_brush_left_hours=integer("side_brush_left_hours"),
            filter_life_percent=integer("filter_life_percent"),
            filter_left_hours=integer("filter_left_hours"),
            cleaning_time_minutes=integer("cleaning_time_minutes"),
            cleaning_area=integer("cleaning_area"),
        )

    def start(self) -> None:
        if self.settings.adapter.lower() == "dreame-p2140p-miot":
            self.device.call_action("start")
        else:
            self.device.start()

    def pause(self) -> None:
        if self.settings.adapter.lower() == "dreame-p2140p-miot":
            self.device.call_action("stop")
            return
        method = getattr(self.device, "pause", None) or getattr(self.device, "stop", None)
        if method is None:
            raise NotImplementedError("Pause/stop is not supported by this adapter")
        method()

    def dock(self) -> None:
        if self.settings.adapter.lower() == "dreame-p2140p-miot":
            self.device.call_action("home")
        else:
            self.device.home()

    def locate(self) -> None:
        if self.settings.adapter.lower() == "dreame-p2140p-miot":
            self.device.call_action("locate")
            return
        method = (
            getattr(self.device, "find", None)
            or getattr(self.device, "identify", None)
            or getattr(self.device, "play_sound", None)
        )
        if method is None:
            raise NotImplementedError("Locate is not supported by this adapter")
        method()


class FakeVacuumAdapter:
    """Deterministic in-memory adapter used only by explicit integration tests."""

    def __init__(self) -> None:
        self.state = "docked"

    def status(self) -> StatusResponse:
        return StatusResponse(
            state=self.state,
            battery=80,
            is_cleaning=self.state == "cleaning",
            is_docked=self.state == "docked",
            is_returning=self.state == "returning",
            adapter="fake",
            model="fake.vacuum.test",
        )

    def start(self) -> None:
        self.state = "cleaning"

    def pause(self) -> None:
        self.state = "paused"

    def dock(self) -> None:
        self.state = "returning"

    def locate(self) -> None:
        return None


class VacuumRuntime:
    def __init__(self, settings: BridgeSettings, adapter: Any | None = None):
        self.settings = settings
        self._lock = asyncio.Lock()
        if adapter is not None:
            self.adapter = adapter
        elif settings.fake:
            self.adapter = FakeVacuumAdapter()
        else:
            token = keyring.get_password(KEYRING_SERVICE, KEYRING_ACCOUNT)
            if not token:
                raise RuntimeError("Local token is absent from Windows Credential Manager")
            self.adapter = PythonMiioAdapter(settings, token)

    async def read_status(self) -> StatusResponse:
        async with self._lock:
            last_error: Exception | None = None
            for attempt in range(2):
                try:
                    return await asyncio.wait_for(
                        asyncio.to_thread(self.adapter.status), self.settings.operation_timeout
                    )
                except Exception as error:  # python-miio exposes several transport exception types
                    last_error = error
                    if attempt == 0:
                        await asyncio.sleep(0.25)
            assert last_error is not None
            raise last_error

    async def command(self, capability: Capability) -> None:
        method_name = {
            Capability.START: "start",
            Capability.PAUSE: "pause",
            Capability.DOCK: "dock",
            Capability.LOCATE: "locate",
        }.get(capability)
        if method_name is None:
            raise ValueError("Unknown or read-only capability")
        async with self._lock:
            method: Callable[[], None] = getattr(self.adapter, method_name)
            await asyncio.wait_for(asyncio.to_thread(method), self.settings.operation_timeout)


def create_app(settings: BridgeSettings | None = None, adapter: Any | None = None) -> FastAPI:
    settings = settings or load_settings()
    runtime: VacuumRuntime | None = None
    runtime_error: str | None = None
    if settings.configured:
        try:
            runtime = VacuumRuntime(settings, adapter)
        except Exception as error:
            runtime_error = str(error)

    @asynccontextmanager
    async def lifespan(_: FastAPI):
        LOGGER.info("Bridge started on loopback; configured=%s adapter=%s", runtime is not None, settings.adapter)
        yield
        LOGGER.info("Bridge shutdown complete")

    application = FastAPI(
        title="Xiaomi Vacuum LAN Bridge",
        docs_url=None,
        redoc_url=None,
        openapi_url=None,
        lifespan=lifespan,
    )

    @application.exception_handler(asyncio.TimeoutError)
    async def timeout_handler(_, __):
        return JSONResponse(status_code=504, content={"code": "device_timeout", "detail": "Vacuum operation timed out"})

    @application.exception_handler(StarletteHTTPException)
    async def http_error_handler(_, error: StarletteHTTPException):
        code = error.headers.get("X-Error-Code", "request_error") if error.headers else "request_error"
        return JSONResponse(status_code=error.status_code, content={"code": code, "detail": str(error.detail)})

    @application.exception_handler(Exception)
    async def generic_error_handler(_, error: Exception):
        LOGGER.warning("Vacuum operation failed: %s", type(error).__name__)
        return JSONResponse(status_code=502, content={"code": "device_error", "detail": "Vacuum operation failed"})

    @application.get("/health", response_model=HealthResponse)
    async def health() -> HealthResponse:
        return HealthResponse(
            status="ok" if runtime is not None else "degraded",
            configured=runtime is not None,
            adapter=settings.adapter,
            model=settings.model,
        )

    def require_runtime() -> VacuumRuntime:
        if runtime is None:
            raise HTTPException(
                status_code=503,
                detail=runtime_error or "Vacuum profile/token is not configured",
                headers={"X-Error-Code": "not_configured"},
            )
        return runtime

    if Capability.STATUS in settings.capabilities:
        @application.get("/status", response_model=StatusResponse)
        async def status() -> StatusResponse:
            return await require_runtime().read_status()

    def register_command(path: str, capability: Capability) -> None:
        async def endpoint() -> OperationResponse:
            await require_runtime().command(capability)
            return OperationResponse(
                success=True,
                operation=capability.value,
                message="Command accepted by the local device adapter",
            )

        application.add_api_route(path, endpoint, methods=["POST"], response_model=OperationResponse)

    for path, capability in (
        ("/start", Capability.START),
        ("/pause", Capability.PAUSE),
        ("/dock", Capability.DOCK),
        ("/locate", Capability.LOCATE),
    ):
        if capability in settings.capabilities:
            register_command(path, capability)

    return application


app = create_app()


def _manage_token(action: str) -> int:
    if action == "store-token":
        token = getpass.getpass("Local Xiaomi token (input hidden): ").strip()
        if len(token) != 32 or any(character not in "0123456789abcdefABCDEF" for character in token):
            raise SystemExit("Token must contain exactly 32 hexadecimal characters")
        keyring.set_password(KEYRING_SERVICE, KEYRING_ACCOUNT, token.lower())
        print("Token stored in Windows Credential Manager.")
        return 0
    if action == "delete-token":
        try:
            keyring.delete_password(KEYRING_SERVICE, KEYRING_ACCOUNT)
        except keyring.errors.PasswordDeleteError:
            pass
        print("Token removed from Windows Credential Manager.")
        return 0
    raise SystemExit("Unsupported token action")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Manage the protected local Xiaomi token")
    parser.add_argument("action", choices=("store-token", "delete-token"))
    arguments = parser.parse_args()
    raise SystemExit(_manage_token(arguments.action))
