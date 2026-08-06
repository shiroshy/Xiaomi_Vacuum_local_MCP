# Xiaomi Vacuum MCP в Termux (Android ARM64)

Эта ветка запускает локальный MCP-сервер для Xiaomi Mi Robot Vacuum-Mop 2 (`dreame.vacuum.p2140p`) на Android ARM64 через Termux без root, Docker, PRoot/Debian и облачных команд Xiaomi.

```text
MCP-клиент → Node.js MCP server (127.0.0.1:5050/mcp)
                       ↓ фиксированный subprocess API
              Python + python-miio
                       ↓ UDP miIO/MIoT, домашняя LAN
              dreame.vacuum.p2140p
```

## Результат аудита исходного проекта

| Область | Windows-версия | Termux-ветка |
|---|---|---|
| Основной runtime | C# / ASP.NET Core, `net10.0` | Node.js LTS, официальный `@modelcontextprotocol/sdk@1.30.0` |
| Команда запуска | `scripts/run-dev.ps1` | `./start-termux.sh` |
| MCP-транспорт | stateless Streamable HTTP | stateless Streamable HTTP |
| MCP endpoint | `http://127.0.0.1:5050/mcp` | тот же адрес |
| Адаптер пылесоса | Python 3.12, FastAPI bridge, `python-miio==0.5.12` | короткий Python subprocess, `python-miio==0.5.12` |
| Локальный протокол | UDP miIO и проверенные MIoT properties/actions для `dreame.vacuum.p2140p` | без изменения mapping и команд |
| IP | `config/local.settings.json` или environment | корневой `.env` или environment |
| Токен | Windows Credential Manager/WinVault | корневой `.env` с mode `600` или environment |
| Tunnel key | DPAPI-файл Windows | не поддерживается этой веткой |

Windows-специфичные части исходной версии: PowerShell/`winget`, Python Launcher `py`, пути `.exe`, Windows Credential Manager через `keyring`, DPAPI, Task Scheduler, Windows Firewall cmdlets, реестр/Windows identity APIs и Windows x64 tunnel client. Они не вызываются Termux-скриптами и не удалены из репозитория, поэтому рабочий Windows-сценарий сохранён.

### Почему MCP-слой не запускается как обычный `.NET linux-arm64`

Официальные Linux-сборки .NET рассчитаны на Linux ABI и glibc (`libc6`), тогда как Termux работает напрямую поверх Android/Bionic со своими путями и пакетами. Совпадение архитектуры ARM64 не означает бинарную совместимость. Поддерживаемого Android/Termux host для существующего ASP.NET Core приложения в проекте нет. Поэтому переписан только небольшой MCP-фасад; Python mapping, названия пяти инструментов, строгие пустые schemas, state checks, тайм-ауты и LAN-поведение сохранены.

Источники: [установка .NET на Linux](https://learn.microsoft.com/dotnet/core/install/linux-scripted-manual), [окружение исполнения Termux](https://github.com/termux/termux-packages/wiki/Termux-execution-environment).

## Требования

- OPPO A91 с реально доступным 64-битным Android userspace (`uname -m` должен вернуть `aarch64` или `arm64`);
- актуальный Termux из [F-Droid или GitHub Releases](https://github.com/termux/termux-app#installation), не устаревшая Play Store версия;
- телефон и пылесос в одной Wi-Fi подсети без client/AP isolation;
- известные локальные IP и 32-hex miIO token именно этого пылесоса;
- для фоновой работы отключённая оптимизация батареи ColorOS для Termux.

На момент аудита (2026-08-06) официальный репозиторий Termux публиковал Python `3.14.6`, Node.js LTS `24.18.0` и `python-cryptography` `50.0.0`. Termux — rolling distribution, поэтому системные пакеты устанавливаются совместимым набором из одного актуального репозитория, а не удерживаются на старых номерах. Прикладные зависимости воспроизводимы: `python-miio==0.5.12`, остальные Python-пакеты закреплены в `requirements-termux.txt`, npm-пакеты — в `package-lock.json`.

## Точная установка на OPPO

В Termux выполните:

```bash
pkg update -y
pkg install -y git
git clone --branch termux-arm64 --single-branch https://github.com/shiroshy/Xiaomi_Vacuum_local_MCP.git
cd Xiaomi_Vacuum_local_MCP
chmod +x install-termux.sh start-termux.sh local-test-termux.sh
./install-termux.sh
```

Скрипт проверяет ARM64 и отсутствие root, обновляет Termux, устанавливает Python/Node.js и сборочные зависимости, создаёт `python/.venv-termux`, устанавливает закреплённые Python и npm зависимости и запускает offline/fake-тесты. `netifaces`, Xiaomi cloud helpers и Windows keyring намеренно не устанавливаются: они не нужны для прямого соединения с известным IP и добавляют несовместимые или лишние нативные/облачные зависимости.

Отредактируйте созданный секретный файл:

```bash
nano .env
chmod 600 .env
```

Содержимое:

```dotenv
XIAOMI_VACUUM_IP=192.168.1.100
XIAOMI_VACUUM_TOKEN=YOUR_32_HEX_TOKEN
XIAOMI_VACUUM_TIMEOUT_SECONDS=12
```

Токен не передаётся в аргументах процесса, не возвращается через MCP и не записывается в журналы. `.env` исключён из Git. Вместо файла можно экспортировать две обязательные переменные окружения с теми же именами.

Если токен уже сохранён Windows-версией в Credential Manager, его не нужно получать повторно. В Windows откройте Termux-ветку и выполните безопасный экспорт, указав путь к рабочей Windows-копии проекта:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\export-termux-env.ps1 `
  -SourceRepository 'C:\путь\к\Windows-копии\Xiaomi_Vacuum_local_MCP'
```

Скрипт берёт IP из `config/local.settings.json`, токен непосредственно из WinVault и создаёт корневой `.env`. Значение токена не появляется в консоли или аргументах процесса. Файл не отправляется через Git — перенесите его на телефон отдельно и положите в корень клонированного репозитория.

## Проверка без MCP-клиента

Сначала безопасные команды:

```bash
./local-test-termux.sh status
./local-test-termux.sh locate
```

Команды движения требуют явного флага:

```bash
./local-test-termux.sh start --allow-movement
./local-test-termux.sh stop --allow-movement
./local-test-termux.sh dock --allow-movement
```

`pause` сохраняет проверенное поведение модели: MIoT `Stop Sweeping` переводит `dreame.p2140p` в `idle`, а не в возобновляемую paused-сессию.

## Запуск MCP

```bash
./start-termux.sh
```

Готовность и журнал:

```bash
curl http://127.0.0.1:5050/healthz
tail -f logs/termux-mcp.log
```

MCP endpoint: `http://127.0.0.1:5050/mcp`. Он слушает только loopback и публикует:

- `vacuum_get_status`;
- `vacuum_start_cleaning`;
- `vacuum_pause_cleaning`;
- `vacuum_return_to_dock`;
- `vacuum_locate`.

Произвольных raw/shell/MIoT-команд нет. Один вызов к устройству выполняется за раз. После потери Wi-Fi сервер остаётся запущенным, сообщает `device_unavailable`, дважды пробует только безопасное чтение статуса и автоматически использует восстановившуюся сеть при следующем запросе. Команды движения никогда автоматически не повторяются.

Остановка — `Ctrl+C`; shell передаёт `SIGTERM`, Node перестаёт принимать соединения и завершает дочерние процессы. Для работы с выключенным экраном разрешите Termux фоновую работу и исключите его из оптимизации батареи ColorOS. `termux-wake-lock` используется автоматически, если доступен Termux:API.

Журналы находятся в `logs/termux-mcp.log` (структурированный audit log, ротация после 2 MiB) и `logs/termux-console.log`. Имена полей, похожие на token/password/secret/API key, отфильтровываются.

## Secure MCP Tunnel

Текущий официальный Secure MCP Tunnel **не подтверждён для Android/Termux ARM64 и остаётся отдельной нерешённой задачей**. Проверенный при аудите релиз `v0.0.10` предоставляет `linux-arm64`, собранный как Linux executable, но не `android-arm64`; статическая сборка и одинаковая ISA сами по себе не являются гарантией запуска и стабильной фоновой работы под Android. Termux-скрипты tunnel не скачивают и не запускают. До отдельной проверки/официальной Android-сборки MCP доступен только локальным клиентам на телефоне; порт роутера открывать не следует.

См. [официальные релизы OpenAI tunnel-client](https://github.com/openai/tunnel-client/releases).

## Известные ограничения

- Установка и реальное управление должны быть окончательно проверены на самом OPPO A91; Windows-тесты не могут доказать совместимость Android/Bionic или доступность домашней Wi-Fi сети.
- Если `uname -m` показывает `armv7l`, установлен 32-битный userspace: этот вариант намеренно не поддерживается.
- ColorOS может завершить Termux в фоне, пока для приложения не отключена оптимизация батареи.
- На Android не выполняются discovery, Xiaomi cloud login или извлечение токена. Нужны уже известные IP/token; облачные команды после этого не используются.
- DHCP-адрес пылесоса желательно зарезервировать в роутере, но скрипты настройки роутера не меняют.
- MCP остаётся loopback-only до появления проверенного аутентифицированного Android tunnel.
