-- macro.luau — макро-ядро для «Игры Армагеддона» (place 109353126672645).
-- Достаёт клиентский Simulation через Turns.OnClientEvent, шлёт ВАЛИДНЫЕ Intent-ы в формате клиента.
-- Формат: Intent:FireServer(id, arg1, arg2, ...), нацию-отправителя сервер подставляет сам.

local RS = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local lp = Players.LocalPlayer

local Intent = {
    Attack = 2, Build = 8, Research = 9, Launch = 10, Airstrike = 12,
    Propose = 13, Respond = 14, Break = 15, Gift = 18, Embargo = 19, Target = 20,
    LaunchAll = 21, Retreat = 22, Demolish = 40, Warship = 16, SendWarship = 17,
}
local Structure = { City = 1, Port = 2, Fort = 3, Enrichment = 4, Silo = 5, SAM = 6,
    Radar = 7, ABM = 8, Laser = 9, OrbitalNet = 10, Factory = 11, RailHub = 12 }

local function getSim()
    for _, c in ipairs(getconnections(RS.Remotes.Turns.OnClientEvent)) do
        local ok, up = pcall(function() return debug.getupvalue(c.Function, 1) end)
        if ok and type(up) == "table" and up.sim and up.mirror then return up end
    end
end

local MC = getSim()
if not MC then error("MatchController.sim not found — матч ещё не идёт") end

local cfg = {
    enabled = true,
    autoExpand = true,      -- авто-Attack по нейтралам (target=0)
    expandShare = 100,
    autoBuild = true,
    buildOrder = { Structure.Fort, Structure.City, Structure.Factory, Structure.SAM },
    autoResearch = true,
    researchOrder = { 1, 2 },
    interval = 0.5,
}

local last = 0
local function send(...) last = os.clock(); RS.Remotes.Intent:FireServer(...) end

local function freeOwnTile(a, myId)
    for t = 0, a.size - 1 do
        if a:ownerOf(t) == myId and a:isLand(t) and not a.structureAt[t] then
            return t
        end
    end
    return nil
end

local function nextKind(a, myId)
    local owned = {}
    for _, s in ipairs(a.structures) do
        if not s.destroyed then
            local o = a:ownerOf(s.tile)
            owned[o] = owned[o] or {}
            owned[o][s.kind] = (owned[o][s.kind] or 0) + 1
        end
    end
    for _, k in ipairs(cfg.buildOrder) do
        if (owned[myId] and owned[myId][k] or 0) < 2 then return k end
    end
end

local function tick()
    local a = MC.sim
    local myId = lp:GetAttribute("NationId")
    local me = myId and a.nations[myId]
    if not (a and me and me.alive and me.spawned) then return end
    if a:inSpawnPhase() or a.ended then return end
    if os.clock() - last < cfg.interval then return end

    if cfg.autoExpand and (me.troops or 0) > 100 then
        -- target = 0 => расширение на нейтральные земли; sharePercent = cfg.expandShare
        -- В applyIntent для target=0: a1:attack(sender=u3, a2[3]=0, troops, nil, a2[5]).
        -- В клиенте дикие земли: Attack(0, share, aim?) — проверим: CommandController шлёт (2, target, share, aim).
        send(Intent.Attack, 0, cfg.expandShare, nil)
    end

    if cfg.autoBuild then
        local kind = nextKind(a, myId)
        if kind then
            local tile = freeOwnTile(a, myId)
            if tile then send(Intent.Build, tile, kind) end
        end
    end
end

task.spawn(function()
    while cfg.enabled do tick(); task.wait(0.1) end
end)

getgenv().StratMacro = { cfg = cfg, MC = MC, Intent = Intent, Structure = Structure, tick = tick }
print("[strategy-recon] macro up; getgenv().StratMacro")
return true
