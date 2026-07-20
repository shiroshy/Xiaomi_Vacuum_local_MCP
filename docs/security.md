# Безопасность

## Модель угроз

Проект защищает локальный miIO/MIoT token, возможность физического запуска устройства, loopback MCP endpoint и audit-логи. Учитываются утечки через Git, логи и аргументы процессов, случайное управление другим Xiaomi-устройством, повтор state-changing команд и публикация локального API в сеть.

## Хранение секретов

- Xiaomi token хранится в Windows Credential Manager через Python `keyring` под service `XiaomiVacuumMcp`, account `vacuum-token`.
- OpenAI Tunnel API key для автозапуска хранится как current-user DPAPI ciphertext в игнорируемом `config/tunnel/`.
- C# MCP server не получает Xiaomi token, Xiaomi-пароль или Tunnel API key.
- Одноразовый `.env` принимает только `XIAOMI_VACUUM_TOKEN` и `OPENAI_TUNNEL_API_KEY`, после успешного импорта переносит их в защищённые хранилища и удаляется.
- Пароли и токены не передаются в аргументах командной строки и не пишутся в JSON-конфигурацию.

## Сетевая изоляция

- Python bridge: только `127.0.0.1:8765`.
- C# MCP server: только `127.0.0.1:5050`.
- Tunnel health endpoint: только `127.0.0.1:8080`.
- Порт роутера не открывается. Secure MCP Tunnel создаёт исходящее HTTPS-соединение и ограничивается привязанными OpenAI organization/workspace.
- CORS разрешён только для loopback MCP Inspector origins; `AllowedHosts` ограничен loopback.

## Разрешённая поверхность

Публикуются только `status`, `start`, `pause`, `dock` и `locate`, если они присутствуют в подтверждённом `vacuum-profile.json`. Не реализованы универсальные команды `execute_raw_command`, `call_miot_action`, `set_arbitrary_property`, `run_shell` и передача произвольных action/property identifiers.

State-changing запросы не повторяются автоматически. Status может быть повторён один раз. Все вызовы сериализуются одним lock и ограничены timeout.

## Логи

C# audit log содержит tool name, случайный audit ID, результат, признак изменения состояния и безопасный error code. Python пишет lifecycle, adapter и тип ошибки. Token, пароль, Xiaomi DID, account identifiers и raw cloud responses не логируются. Если секрет необходимо показать диагностически, допускается только маска вида `abcd************************1184`.

## Удаление и ротация

Удалить Xiaomi token:

```powershell
$env:PYTHONPATH = "$PWD\python"
.\python\.venv\Scripts\python.exe -m vacuum_bridge.bridge delete-token
```

Удалить автозапуск и сохранённый Tunnel API key:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\remove-background-startup.ps1 -RemoveStoredTunnelKey
```

Для ротации удалите старую запись, получите новый LAN token законным способом и повторите импорт. Доступ к Xiaomi-устройству также можно отозвать штатной перепривязкой/сбросом в официальном приложении; после этого удалите старый token из Credential Manager.

## Перед публикацией

Проверьте `git status`, staged diff и выполните поиск секретов. `.gitignore` исключает `.env`, venv, local settings, фактический vacuum profile, tunnel profiles/DPAPI, логи, временные файлы, сертификаты и приватные ключи.
