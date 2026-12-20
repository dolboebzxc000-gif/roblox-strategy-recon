# Игра Армагеддона (place 109353126672645) — разведка

## Что за игра
Пошаговая стратегия на сетке (55 наций в матче, режим КОМАНДЫ). Lockstep: клиент и сервер
считают один и тот же `Simulation` (модуль в ReplicatedStorage.Modules.Sim), синхронизация
через `Turns`/`RequestSync`, сверка по `Hash`.

## Ремоуты (ReplicatedStorage.Remotes)
MatchStart, Turns, Hash, MatchRewards, RequestSync, Intent, Leave, LeaveStatus, SetSetting,
TipHeard, Achievement, SetSpeed, StartMatch, EndMatch, Continuity, MissionProgress, Ranked,
IrisSaid — все RemoteEvent.

Действия игрока идут одним ремоутом **Intent**: `intent:FireServer(id, ...)`.

## Intent enum (Simulation.Intent, из клиентского модуля)
Spawn=1, Attack=2, Join=3, TakeOver=4, Release=5, Boat=6, Build=8, Research=9, Launch=10,
Doctrine=11, Airstrike=12, Propose=13, Respond=14, Break=15, Warship=16, SendWarship=17,
Gift=18, Embargo=19, Target=20, LaunchAll=21, Retreat=22, PocketCapture=23, BotActions=24,
Claim=25, Resign=26, Demolish=40, HoldWarship=41, PlayOn=42, EndMatch=43.
Dev-ветка (только в клиентском коде!): DevSalvo=95, DevBarrage=96, DevFind=97, DevClock=98, DevGrant=99.

## Как клиент шлёт (из контроллеров)
- Attack: `FireServer(2, targetNationId, sharePercent, aimTile)`
- Build: `FireServer(8, tile, kind)`
- Research: `FireServer(9, techId)`
- Airstrike: `FireServer(12, tile)`
- Launch: `FireServer(10, tier, targetTile)`
- Propose: `FireServer(13, subject, pact)` / Respond: `FireServer(14, subject, kind, 0/1)`
- Gift: `FireServer(18, subject, Troops, amount)`
- Embargo: `FireServer(19, subject, 0/1)`
- Target: `FireServer(20, subject)`
- Retreat: `FireServer(22, tile)`
- Demolish: `FireServer(40, tile, 0/1)`
- Spawn: `FireServer(1, tile)` (только в spawn phase)
- Claim: `FireServer(25, nationId)` (сценарный захват)
- Resign: `FireServer(26)`, EndMatch: `FireServer(43)`

## Проверено на живом клиенте
- `FireServer(99, myNationId, 1000000, 0)` — **кредиты не прыгают**: сервер DevGrant не применяет
  (рост 30k->37k за 1.35с — обычный прирост). Серверная сторона, судя по всему, режет id >= 95.
- `FireServer(20, 33, 11)` (Target) прошёл без ошибок (эффект не замерял, но силуэт вызова валиден).

## Архитектура клиента (для инты)
- MatchController: держит `self.sim` (клиентская копия Simulation) и `self.mirror` (SimMirror).
  Достать `sim` из гетгена напрямую нельзя — он в локальной таблице контроллеров (ModuleLoader.run).
- HUD читает sim: `CommandGui.Command.Stats.Credits.Figure` (TextLabel), `Troops.Figure.Value`,
  `HudGui.Status.Readout.Owner.*`, `MapNames.Viewport.Shaker.Map.Name<Id>.Troops`.
- Сервер шлёт `MapNames`/`MapUnits`/`HudGui` — это и есть готовая разведка по всем нациям
  (войска, земля, статус), без единого эксплойта.

## Файлы
- `dump/` — исходники ключевых модулей (Simulation, SimConfig, Weapons, Structures, Diplomacy,
  Trade, Warships, Convoys, Pockets, NavGraph, SimSnapshot, SimMirror, MapCodec, Remotes, Doctrines).
- `fetch_script.py` — скачать скрипт кусками; `probe.py` — грепы по индексу; `mcp.py` — вызов MCP Real.

## Формат ремоута Intent (проверено на живом матче)
Клиент шлёт `Intent:FireServer(id, args...)`; сервер пересобирает запись `{id, senderNation, args...}`
и рассылает всем через `Turns.OnClientEvent(matchId, tick, intents)`. В `Turns` интенты приходят УЖЕ
упакованными: `intents = {id, buffer}` (например `{24, buffer(7)}` — это BotActions сервера).
Сервер сам подставляет нацию-отправителя: `Build(8, victimId, tile, kind)` построить за чужого
не вышло (структура на чужом тайле не появилась). Значит подмена отправителя не проходит.

Итоговые форматы клиента (то, что надо слать):
- Attack: `FireServer(2, targetNationId, sharePercent, aimTile)` — share клампится 1..100 в Simulation.
- Build: `FireServer(8, tile, kind)`; Demolish: `FireServer(40, tile, 0|1)`
- Research: `FireServer(9, techId)`; Launch: `FireServer(10, tier, targetTile)`; Airstrike: `FireServer(12, tile)`
- Propose: `(13, subject, pact)`; Respond: `(14, subject, kind, accept)`; Break: `(15, subject)`
- Gift: `(18, subject, GiftKind, amount)`; Embargo: `(19, subject, 0|1)`; Target: `(20, subject)`
- Spawn: `(1, tile)` (только фаза спавна); Claim: `(25, nationId)` (сценарный); Resign: `(26)`

## Что проверено сервером (живые тесты)
- DevGrant(99, ...) → отклонён (кредиты росли обычным темпом). Dev-ветка на сервере закрыта.
- `Build` за чужую нацию → отклонён (нация подставляется сервером).
- Обычный `Build` на своём тайле → прошёл (credits списалось, структура появилась).

## Главный практический вектор
Полный клиентский `Simulation` доступен через `getconnections(ReplicatedStorage.Remotes.Turns.OnClientEvent)`
→ `debug.getupvalue(c.Function, 1)` = MatchController с полями `.sim`, `.mirror`.
Оттуда читается ВСЁ: нации (troops/credits/uranium/tiles/team/allies/target/research/doctrine),
структуры (`sim.structures`), атаки (`sim.attacks`), корабли, депозиты, `sim.via`, `sim.tick`.
Скрипты: `get_sim.luau` (доступ), `intel.luau` (оверлей), `macro.luau` (авто-расширение/стройка).
