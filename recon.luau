--[[
    roblox-strategy-recon / recon.luau
    Разведка клиента для Roblox-стратегий (HOI4-подобных: Rise of Nations, Grand Strategy,
    World Conquest, Countryballs, Nations at War и т.п.).

    Что делает:
      1. Снимает дерево ReplicatedStorage / Workspace / StarterGui (что вообще реплицировано клиенту).
      2. Находит все RemoteEvent / RemoteFunction / UnreliableRemoteEvent и хакает их вызовы.
      3. Логирует аргументы FireServer / InvokeServer / Fire (с типами и вложенными таблицами).
      4. Складывает всё в один файл, который можно скинуть в чат/репу для разбора.

    Запуск: вставить в исполнитель, поиграть 5-10 минут, забрать файл recon_<PlaceId>.txt
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local LP = Players.LocalPlayer
local OUT = {}
local SEEN = {}
local REMOTE_HITS = {}

local function out(s)
    table.insert(OUT, s)
end

local function trunc(s, n)
    s = tostring(s)
    if #s > n then return s:sub(1, n) .. ("...<%d>"):format(#s) end
    return s
end

local function ser(v, depth, seen)
    depth = depth or 0
    seen = seen or {}
    local t = typeof(v)
    if t == "string" then
        return ("%q"):format(trunc(v, 200))
    elseif t == "number" or t == "boolean" or t == "nil" then
        return tostring(v)
    elseif t == "Instance" then
        return ("Instance(%s)"):format(v:GetFullName())
    elseif t == "table" then
        if seen[v] then return "<cycle>" end
        if depth > 3 then return "<table>" end
        seen[v] = true
        local parts = {}
        local n = 0
        for k, val in pairs(v) do
            n += 1
            if n > 40 then parts[#parts + 1] = "..."; break end
            parts[#parts + 1] = ("%s=%s"):format(tostring(k), ser(val, depth + 1, seen))
        end
        seen[v] = nil
        return "{" .. table.concat(parts, ", ") .. "}"
    elseif t == "Vector3" or t == "Vector2" or t == "CFrame" or t == "Color3" or t == "UDim2" then
        return tostring(v)
    else
        return ("<%s %s>"):format(t, trunc(tostring(v), 80))
    end
end

local function sig(remote, args)
    local s = remote:GetFullName() .. "|"
    local ok, body = pcall(function()
        local parts = {}
        for i = 1, #args do parts[i] = ser(args[i], 2) end
        return table.concat(parts, ",")
    end)
    return s .. (ok and body or "?"), ok and body or "?"
end

local function log_call(kind, remote, args)
    local key, body = sig(remote, args)
    local rec = REMOTE_HITS[key]
    if rec then
        rec.count += 1
        return
    end
    REMOTE_HITS[key] = { count = 1 }
    local line = ("[%s] %s(%s)"):format(kind, remote:GetFullName(), body)
    out(line)
    print(line)
end

-- 1. Шапка
out("=== roblox-strategy-recon ===")
out(("time=%s placeId=%d jobId=%s"):format(os.date("!%Y-%m-%d %H:%M:%S"), game.PlaceId, tostring(game.JobId)))
local okInfo, info = pcall(function()
    return game:GetService("MarketplaceService"):GetProductInfo(game.PlaceId)
end)
out(("game=%s"):format(trunc(tostring((okInfo and info and info.Name) or "?"), 120)))
out(("localPlayer=%s userId=%d"):format(LP.Name, LP.UserId))
out("")

-- 2. Дерево: где лежит состояние мира
local function dump_tree(root, maxDepth, maxNodes, label)
    out(("--- TREE %s (%s) ---"):format(label, root:GetFullName()))
    local nodes = 0
    local function walk(inst, depth)
        if depth > maxDepth or nodes > maxNodes then return end
        nodes += 1
        local kids = #inst:GetChildren()
        local extra = ""
        if inst:IsA("RemoteEvent") or inst:IsA("RemoteFunction") or inst:IsA("UnreliableRemoteEvent") or inst:IsA("BindableEvent") then
            extra = " <REMOTE>"
        elseif inst:IsA("ModuleScript") then
            extra = " <MODULE>"
        end
        out(("%s%s [%s] children=%d%s"):format(string.rep("  ", depth), inst.Name, inst.ClassName, kids, extra))
        for _, c in ipairs(inst:GetChildren()) do
            walk(c, depth + 1)
        end
    end
    walk(root, 0)
    if nodes > maxNodes then out(("  ... обрезано на %d узлах"):format(maxNodes)) end
    out("")
end

dump_tree(ReplicatedStorage, 4, 600, "ReplicatedStorage")
dump_tree(Workspace, 3, 400, "Workspace")
local okSgui, sgui = pcall(function() return game:GetService("StarterGui") end)
if okSgui and sgui then dump_tree(sgui, 3, 200, "StarterGui") end

-- 3. Все ремоуты одним списком
local remotes = {}
local function collect(inst)
    for _, d in ipairs(inst:GetDescendants()) do
        if d:IsA("RemoteEvent") or d:IsA("RemoteFunction") or d:IsA("UnreliableRemoteEvent") or d:IsA("BindableEvent") or d:IsA("BindableFunction") then
            table.insert(remotes, d)
        end
    end
end
local places = { ReplicatedStorage, Workspace, game:GetService("ReplicatedFirst") }
for _, p in ipairs(places) do collect(p) end
-- ремоуты, которые живут в PlayerGui / PlayerScripts (частая практика)
pcall(function()
    for _, d in ipairs(LP:GetDescendants()) do
        if d:IsA("RemoteEvent") or d:IsA("RemoteFunction") or d:IsA("UnreliableRemoteEvent") then
            table.insert(remotes, d)
        end
    end
end)

out(("--- REMOTES (%d) ---"):format(#remotes))
for _, r in ipairs(remotes) do
    out(("%s [%s]"):format(r:GetFullName(), r.ClassName))
end
out("")

-- 4. Хук вызовов
local function hook_all()
    local hooked = 0
    -- 4.1 per-instance: в большинстве исполнителей работает и проще метаметода
    for _, r in ipairs(remotes) do
        if r:IsA("RemoteEvent") or r:IsA("UnreliableRemoteEvent") then
            if r.FireServer then
                local old = r.FireServer
                local ok = pcall(function()
                    r.FireServer = function(self, ...)
                        log_call("FireServer", r, { ... })
                        return old(self, ...)
                    end
                end)
                if ok then hooked += 1 end
            end
        elseif r:IsA("RemoteFunction") then
            if r.InvokeServer then
                local old = r.InvokeServer
                local ok = pcall(function()
                    r.InvokeServer = function(self, ...)
                        log_call("InvokeServer", r, { ... })
                        return old(self, ...)
                    end
                end)
                if ok then hooked += 1 end
            end
        end
    end
    -- 4.2 namecall-хук как страховка (ловит всё, что не удалось обернуть)
    local ok, hookmetamethod = pcall(function() return hookmetamethod end)
    if ok and hookmetamethod then
        local mt = getrawmetatable(game)
        local oldNamecall = mt.__namecall
        setreadonly(mt, false)
        mt.__namecall = newcclosure(function(self, ...)
            local method = getnamecallmethod()
            if (method == "FireServer" or method == "InvokeServer" or method == "Fire")
                and (self:IsA("RemoteEvent") or self:IsA("RemoteFunction") or self:IsA("UnreliableRemoteEvent") or self:IsA("BindableEvent") or self:IsA("BindableFunction")) then
                log_call(method, self, { ... })
            end
            return oldNamecall(self, ...)
        end)
        setreadonly(mt, true)
    end
    return hooked
end

local hookedN = hook_all()
out(("hooked=%d (namecall-hook %s)"):format(hookedN, (pcall(function() return hookmetamethod end) and "on" or "off")))
out("")
out("=== LOG (живой, обновляется по мере игры) ===")

-- 5. Периодический сброс в файл (если есть writefile)
local SUP = { "writefile", "isfile", "readfile" }
local canWrite = true
for _, n in ipairs(SUP) do
    local okn = pcall(function() return getfenv()[n] end)
    if not okn then canWrite = false end
end
local okg, genv = pcall(function() return getgenv() end)
if okg and genv then
    canWrite = type(genv.writefile) == "function"
end

local FILE = ("recon_%d.txt"):format(game.PlaceId)
local function flush()
    if not canWrite then return end
    pcall(function()
        writefile(FILE, table.concat(OUT, "\n"))
    end)
end

local function summary()
    local lines = {}
    for key, rec in pairs(REMOTE_HITS) do
        table.insert(lines, ("%dx  %s"):format(rec.count, key))
    end
    table.sort(lines)
    return lines
end

task.spawn(function()
    while true do
        task.wait(10)
        flush()
    end
end)

-- 6. Финал: команда через getgenv().recon_dump() — сбросить в файл и в консоль
if okg and genv then
    genv.recon_dump = function()
        out("")
        out("=== SUMMARY (по частоте вызовов) ===")
        for _, l in ipairs(summary()) do out(l) end
        flush()
        print(("recon: %d строк, файл %s"):format(#OUT, canWrite and FILE or "НЕДОСТУПЕН (нет writefile)"))
        return table.concat(OUT, "\n")
    end
end

print(("[recon] ремоутов=%d, захукано=%d, файл=%s"):format(#remotes, hookedN, canWrite and FILE or "нет writefile — выгрузи через recon_dump()"))
flush()
