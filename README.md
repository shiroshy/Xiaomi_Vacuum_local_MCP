# Xiaomi Vacuum Local MCP

Локальный MCP-сервер для управления одним роботом-пылесосом Xiaomi без Home Assistant, Docker, виртуальных машин и облачных команд после получения LAN-токена.

```text
ChatGPT → OpenAI Secure MCP Tunnel → C#/.NET MCP Server
                                      ↓ loopback
                                Python bridge
                                      ↓ miIO/MIoT по LAN
                                Xiaomi vacuum
```

Основной сервер написан на C# и использует официальный `ModelContextProtocol.AspNetCore`. Python нужен только как узкий адаптер к `python-miio`.

## Возможности

MCP endpoint `http://127.0.0.1:5050/mcp` публикует только пять инструментов:

| MCP tool | Назначение |
|---|---|
| `vacuum_get_status` | Статус, заряд, режим, база и доступные данные расходников |
| `vacuum_start_cleaning` | Начать общую уборку, если она ещё не идёт |
| `vacuum_pause_cleaning` | Остановить/приостановить текущую уборку |
| `vacuum_return_to_dock` | Вернуть устройство на базу |
| `vacuum_locate` | Воспроизвести сигнал поиска |

Произвольные miIO/MIoT-команды, shell-команды и изменение неизвестных свойств намеренно отсутствуют. Все сервисы слушают только loopback.

## Совместимость

Полностью проверено на:

- Xiaomi Mi Robot Vacuum-Mop 2;
- internal model `dreame.vacuum.p2140p`;
- miIO LAN transport с MIoT properties/actions;
- Windows 10/11 x64;
- .NET SDK 10;
- Python 3.12 x64;
- `python-miio==0.5.12`.

Код содержит стандартные адаптеры `python-miio` для ряда Roborock, Dreame, Viomi, G1 и Roidmi, но для других моделей capabilities остаются выключенными до реальной проверки. Не выбирайте адаптер по торговому названию.

> Для `dreame.vacuum.p2140p` команда `vacuum_pause_cleaning` вызывает документированное действие **Stop Sweeping**. Фактический переход — из `sweeping` в `idle`, а не сохранённая paused-сессия.

## Требования

- Windows PowerShell 5.1 или PowerShell 7;
- Git;
- .NET SDK 10;
- Python Launcher и Python 3.12 x64;
- `winget` желателен: `setup.ps1` использует его для установки отсутствующих .NET 10/Python 3.12;
- компьютер и пылесос в одной домашней подсети;
- локальный miIO-токен принадлежащего вам устройства.

## Быстрый старт

### 1. Клонирование и установка

```powershell
git clone https://github.com/shiroshy/Xiaomi_Vacuum_local_MCP.git
Set-Location .\Xiaomi_Vacuum_local_MCP
powershell -ExecutionPolicy Bypass -File .\scripts\setup.ps1
```

Скрипт идемпотентно создаёт `python/.venv`, устанавливает закреплённые Python-зависимости, восстанавливает NuGet-пакеты и собирает решение.

### 2. Обнаружение пылесоса

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\discover-vacuum.ps1
```

Скрипт выполняет локальное UDP discovery на порту 54321, `arp -a` и `Get-NetNeighbor`. Выберите только подтверждённый IP вашего пылесоса, затем создайте локальную конфигурацию:

```powershell
Copy-Item .\config\local.settings.example.json .\config\local.settings.json
notepad .\config\local.settings.json
```

`config/local.settings.json` исключён из Git.

### 3. Получение LAN-токена

Предпочтительный способ — QR-вход через официальный Xiaomi Home без передачи пароля скрипту:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\get-token-via-qr.ps1
```

Отсканируйте показанный QR-код приложением Xiaomi Home и подтвердите вход. Обёртка загружает закреплённую revision Xiaomi Cloud Tokens Extractor, не печатает token/DID и сохраняет единственный найденный токен в Windows Credential Manager.

Если QR-вход недоступен, существует интерактивный fallback:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\get-token-from-cloud.ps1
```

Пароль вводится скрыто, не передаётся в аргументах и не сохраняется.

### 4. Определение модели и создание профиля

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\probe-vacuum.ps1 -WriteProfile
Get-Content .\config\vacuum-profile.json
```

Команда выполняет настоящий локальный `miIO info`. Для проверенной модели `dreame.vacuum.p2140p` она выбирает встроенный `dreame-p2140p-miot` mapping и включает пять проверенных capabilities. Для неизвестной модели команды управления останутся выключенными.

### 5. Локальный запуск

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\run-dev.ps1
```

После готовности:

- Python bridge: `http://127.0.0.1:8765/health`;
- status: `http://127.0.0.1:8765/status`;
- MCP server: `http://127.0.0.1:5050/mcp`;
- server health: `http://127.0.0.1:5050/healthz`.

Проверка статуса:

```powershell
Invoke-RestMethod http://127.0.0.1:8765/status
```

Остановка — `Ctrl+C` в окне `run-dev.ps1`.

## Секреты через одноразовый `.env`

Для одновременного импорта Xiaomi token и OpenAI Tunnel API key:

```powershell
Copy-Item .\.env.example .\.env
notepad .\.env
powershell -ExecutionPolicy Bypass -File .\scripts\import-secrets.ps1
```

Допускаются ровно две переменные:

```dotenv
XIAOMI_VACUUM_TOKEN=
OPENAI_TUNNEL_API_KEY=
```

После проверки Xiaomi token переносится в Windows Credential Manager, API key — в DPAPI текущего пользователя, а plaintext `.env` удаляется. `.env` никогда не коммитится.

## Проверки

Unit и integration tests используют fake adapter и не двигают реальное устройство:

```powershell
dotnet restore .\XiaomiVacuumMcp.sln
dotnet build .\XiaomiVacuumMcp.sln -c Release --no-restore
dotnet test .\XiaomiVacuumMcp.sln -c Release --no-build
```

Read-only hardware-проверка и безопасный `locate`:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\test-local-control.ps1
```

Движение запускается только явным флагом после проверки физического пространства:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\test-local-control.ps1 -AllowMovement
```

Сценарий проверяет исходный статус, start, фактическое изменение состояния, pause/stop, dock и конечное состояние.

## Подключение к ChatGPT

Порт роутера открывать не нужно. Проект поддерживает официальный [OpenAI Secure MCP Tunnel](https://developers.openai.com/api/docs/guides/secure-mcp-tunnels), создающий исходящее HTTPS-соединение.

1. Установите официальный tunnel client с проверкой опубликованной SHA-256:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\setup-secure-tunnel.ps1
```

2. В OpenAI Platform создайте Secure MCP Tunnel и отдельный runtime API key только с разрешением `Tunnels: Use`. Не помещайте ключ в Git.

3. Запустите bridge и MCP через `run-dev.ps1`, затем во втором окне:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\run-secure-tunnel.ps1 `
  -TunnelId 'tunnel_ВАШ_ID'
```

Ключ будет запрошен скрыто и не сохранится. Для сохранённого DPAPI-ключа используйте `-UseStoredKey`.

4. В ChatGPT включите Developer mode, создайте приложение/connector, выберите **Tunnel**, созданный tunnel и режим без upstream OAuth. Подробности: [Connect from ChatGPT](https://developers.openai.com/apps-sdk/deploy/connect-chatgpt).

Локально проверяйте готовность tunnel:

```powershell
Invoke-WebRequest http://127.0.0.1:8080/readyz -UseBasicParsing
```

## Фоновый запуск при входе в Windows

Сначала импортируйте оба ключа через одноразовый `.env` и установите tunnel client. Затем зарегистрируйте задание текущего пользователя, передав ID своего tunnel:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\install-background-startup.ps1 `
  -TunnelId 'tunnel_ВАШ_ID'
powershell -ExecutionPolicy Bypass -File .\scripts\restart-background.ps1
```

Задание `XiaomiVacuumMcp` запускает hidden supervisor с уровнем `Limited`, последовательно ждёт bridge, MCP server и tunnel и перезапускает цепочку после сбоя.

Удаление автозапуска:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\remove-background-startup.ps1
```

Удаление задания вместе с сохранённым tunnel key:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\remove-background-startup.ps1 -RemoveStoredTunnelKey
```

## Удаление Xiaomi token

```powershell
$env:PYTHONPATH = "$PWD\python"
.\python\.venv\Scripts\python.exe -m vacuum_bridge.bridge delete-token
```

После удаления bridge больше не сможет обращаться к устройству.

## Безопасность

- Python API и C# MCP endpoint слушают только `127.0.0.1`.
- C# сервер никогда не получает Xiaomi token или пароль.
- Один mutex/lock сериализует обращения к устройству.
- Повтор разрешён только для read-only status.
- MCP schemas запрещают неизвестные аргументы.
- Токены маскируются и не входят в audit log.
- `execute_raw_command`, `call_miot_action`, `set_arbitrary_property` и `run_shell` отсутствуют.
- Профили tunnel, локальные IP, логи, venv, `.env`, DPAPI-файлы и токены исключены `.gitignore`.

Подробнее: [docs/security.md](docs/security.md).

## Структура

```text
src/XiaomiVacuumMcp.Server          ASP.NET Core + MCP endpoint
src/XiaomiVacuumMcp.Core            состояние и правила управления
src/XiaomiVacuumMcp.Infrastructure  HTTP client к bridge
python/vacuum_bridge                минимальный miIO/MIoT adapter
tests/XiaomiVacuumMcp.Tests         unit + integration tests с fake vacuum
scripts                             setup, discovery, запуск, tunnel и hardware test
config                              только безопасные примеры; локальные файлы игнорируются
```

## Ограничения

- Управление комнатами, зонами, картой и произвольными MIoT actions не реализовано.
- Для работы LAN IP пылесоса должен оставаться стабильным; рекомендуется DHCP reservation на роутере.
- Сброс/перепривязка устройства может изменить локальный токен.
- Проект предназначен для одного подтверждённого пылесоса в доверенной домашней сети.
