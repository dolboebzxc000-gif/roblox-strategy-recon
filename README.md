# roblox-strategy-recon

Разведочный набор для Roblox-стратегий типа HOI4 (Rise of Nations, Grand Strategy, World Conquest,
Countryballs, Nations at War и т.п.). Цель — за один прогон вытащить всё, что нужно для чита:
список ремоутов, их аргументы, дерево реплицированного состояния.

## Связка с Real

У Real есть свой MCP-сервер (`%LOCALAPPDATA%\Real\data\sessions\mcp\endpoint.json`, порт 3872,
Bearer-токен рядом). Он даёт агенту прямой доступ к инжектированному клиенту:

- `remote-spy` / `inbound-spy` — что уходит на сервер и что приходит обратно;
- `record-session` — окно записи ремоутов + значений выражений на одном таймлайне;
- `get-script-content` / `script-grep` / `find-remote-callers` — декомпил и поиск по скриптам игры;
- `fire-remote` / `call-method` — вызов ремоута с произвольными аргументами;
- `watch-value`, `gc-scan`, `spy-closure`, `spy-namecall` — наблюдение за значениями и вызовами;
- `get-descendants-tree`, `get-instance-properties`, `dump-visible-ui`, `list-players`.

Клиент: `mcp.py` в этой папке.

```
python mcp.py ping
python mcp.py tools spy
python mcp.py call list-clients
python mcp.py call get-game-info
python mcp.py call remote-spy '{"limit":50}'
```

Порядок работы: Real запущен → Roblox запущен и заинжекчен (`inject` при необходимости) →
`list-clients` показывает `responsive:true` → `get-game-info` → дальше по инструментам.

## Файлы

| Файл | Что делает |
|---|---|
| `mcp.py` | Клиент к MCP-серверу Real (initialize/tools/list/tools/call через SSE-ответ). |
| `recon.luau` | Одноразовая разведка в самом клиенте: дерево, список ремоутов, хук вызовов, дамп в `recon_<PlaceId>.txt`. |
| `main.luau` | Каркас чита на случай, если MCP недоступен: спай, оверлей, меню, повтор/подмена пакета, конфиг, `getgenv().Strat`. |

## Как идёт разведка

1. `mcp.py call get-game-info` — place, universe, что уже запомнено о игре.
2. `remote-spy` / `record-session` — поиграть 5–10 минут, потрогав движение, атаку, стройку, рекрут,
   ресёрч, трейды, дипломатию, захват.
3. `build-script-index` → `script-grep` / `find-remote-callers` — где серверная логика и что проверяется.
4. `fire-remote` — подмена аргументов: количество, чужой `unitId`, дюп, отрицательные значения.
5. `remember-game` — записать найденные ремоуты и аргументы в память Real, чтобы не искать заново.

## Что уже отмечено в main.luau

- Remote spy: `__namecall` на `FireServer`/`InvokeServer`/`Fire` + реестр ремоутов (`REMOTES`).
- Оверлей (F2) — последние 14 вызовов, фильтр `CONFIG.overlayFilter`.
- Меню (F1) на `Drawing`: Overlay / AutoRepeat / Tamper / Replay / Unload.
- AutoRepeat (F3) — повтор последнего пакета с джиттером (`repeatInterval`, `repeatJitter`).
- Tamper — подмена числовых аргументов последнего пакета на `tamperValue` (по умолчанию 999999).
- Replay (F4), Unload (F5).
- Экспорт: `getgenv().Strat` — `remotes`, `fire(name, ...)`, `replayLast()`, `dump()`, `setRepeat(bool)`, `unload()`.

## Что дописывается после дампа

Секция 5 (`Intel` / `Auto`) — заглушки. После разбора лога:

- `Intel.RevealArmies()` / `RevealEconomy()` / `RevealCapitals()` / `TrackPlayer()` — по тому, где
  реально лежит состояние (папки стран в `Workspace`, таблицы в `ReplicatedStorage`, атрибуты);
- `Auto.BuildQueue()` / `AutoFactories()` / `AutoResearch()` / `AutoCapture()` — по реальным
  именам и аргументам ремоутов;
- эксплойтные обёртки под конкретные дыры: подмена количества, чужой `unitId`, дюп.

## Грабли

- Нет `Drawing` — оверлей и меню не создаются, спай работает через консоль/`Strat.dump()`.
- Нет `writefile` — конфиг не сохраняется, остальное работает.
- Hyperion/Byfron ломает доставку скрипта, но не сам скрипт внутри исполнителя.
