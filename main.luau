--[[
    roblox-strategy-recon / main.luau  —  каркас чита для HOI4-подобной Roblox-стратегии.

    Что уже есть:
      * перехват всех RemoteEvent/RemoteFunction (FireServer / InvokeServer / Fire) с логом аргументов;
      * оверлей прямо в игре: последние вызовы ремоутов (фильтр по имени);
      * повтор последнего пакета (AutoRepeat с джиттером) и его подмена (Tamper: первое число -> tamperValue);
      * конфиг с сохранением в файл + хоткеи + меню на Drawing (самопальное, без внешних библиотек);
      * экспорт в getgenv().Strat — replay(name, ...), dump(), remotes, last;
      * Unload() — снять хуки и почистить оверлей.

    Чего пока нет (ждём дамп из реальной игры):
      * конкретные имена ремоутов и их аргументы;
      * intel-провайдер (где лежит состояние стран/армий на клиенте);
      * auto-макро под конкретные действия (стройка, рекрут, ресёрч).

    Запуск в исполнителе: вставить содержимое файла в скрипт-раннер.
]]

--==========================================================================
-- 0. СЕРВИСЫ / ОКРУЖЕНИЕ
--==========================================================================
local Players            = game:GetService("Players")
local ReplicatedStorage  = game:GetService("ReplicatedStorage")
local Workspace          = game:GetService("Workspace")
local RunService         = game:GetService("RunService")
local UserInputService   = game:GetService("UserInputService")

local LP = Players.LocalPlayer

local ENV = (function()
    local ok, g = pcall(function() return getgenv() end)
    if ok and type(g) == "table" then return g end
    return _G or {}
end)()

local hasDrawing = (typeof(Drawing) == "table" and typeof(Drawing.new) == "function")

local function log(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring(select(i, ...)) end
    print("[STRAT] " .. table.concat(parts, " "))
end

--==========================================================================
-- 1. КОНФИГ
--==========================================================================
local CFG_FILE = "strat_cfg.json"
local CONFIG = {
    overlay        = true,
    overlayFilter  = "",
    tamperArmed    = false,
    repeatEnabled  = false,
    repeatInterval = 0.35,
    repeatJitter   = 0.5,          -- доля от интервала, +-rand
    tamperValue    = 999999,
    menuVisible    = true,
}

local canFs = false
pcall(function() canFs = (type(writefile) == "function" and type(isfile) == "function") end)

local function saveConfig()
    if not canFs then return end
    pcall(function()
        local HttpService = game:GetService("HttpService")
        writefile(CFG_FILE, HttpService:JSONEncode(CONFIG))
    end)
end

local function loadConfig()
    if not canFs then return end
    pcall(function()
        if isfile(CFG_FILE) then
            local HttpService = game:GetService("HttpService")
            local t = HttpService:JSONDecode(readfile(CFG_FILE))
            for k, v in pairs(t) do
                if CONFIG[k] ~= nil then CONFIG[k] = v end
            end
        end
    end)
end
loadConfig()

--==========================================================================
-- 2. РЕЕСТР РЕМОУТОВ + ПЕРЕХВАТ
--==========================================================================
local REMOTES = {}          -- name -> instance
local REMOTES_BY_INST = {}  -- instance -> name
local LAST = nil            -- { name = string, args = {...}, method = string, t = os.clock() }
local LOG_LINES = {}        -- кольцо последних строк для оверлея
local LOG_MAX = 14
local CONNECTIONS = {}
local UNLOADED = false

local function short(v, depth)
    depth = depth or 0
    local t = typeof(v)
    if t == "string" then
        if #v > 28 then return '"' .. v:sub(1, 28) .. '.."' end
        return '"' .. v .. '"'
    elseif t == "number" or t == "boolean" then
        return tostring(v)
    elseif t == "Instance" then
        return v.Name
    elseif t == "table" then
        if depth > 1 then return "{..}" end
        local p, n = {}, 0
        for k, val in pairs(v) do
            n += 1
            if n > 6 then p[#p + 1] = "..."; break end
            p[#p + 1] = tostring(k) .. "=" .. short(val, depth + 1)
        end
        return "{" .. table.concat(p, ",") .. "}"
    end
    return "<" .. t .. ">"
end

local function argsToString(args)
    local p = {}
    for i = 1, #args do p[i] = short(args[i]) end
    return table.concat(p, ", ")
end

local function registerRemote(inst)
    if REMOTES_BY_INST[inst] then return end
    local name = inst:GetFullName()
    -- короткое имя, если уникально
    local shortName = inst.Name
    if REMOTES[shortName] then shortName = name end
    REMOTES[shortName] = inst
    REMOTES_BY_INST[inst] = shortName
end

local function scanRemotes()
    local roots = { ReplicatedStorage, Workspace, game:GetService("ReplicatedFirst"), game:GetService("StarterGui") }
    for _, root in ipairs(roots) do
        local ok, desc = pcall(function() return root:GetDescendants() end)
        if ok then
            for _, d in ipairs(desc) do
                if d:IsA("RemoteEvent") or d:IsA("RemoteFunction") or d:IsA("UnreliableRemoteEvent") or d:IsA("BindableEvent") or d:IsA("BindableFunction") then
                    registerRemote(d)
                end
            end
        end
    end
    pcall(function()
        for _, d in ipairs(LP:GetDescendants()) do
            if d:IsA("RemoteEvent") or d:IsA("RemoteFunction") or d:IsA("UnreliableRemoteEvent") then
                registerRemote(d)
            end
        end
    end)
end
scanRemotes()

local function pushLog(line)
    table.insert(LOG_LINES, 1, line)
    if #LOG_LINES > LOG_MAX then table.remove(LOG_LINES, LOG_MAX + 1) end
end

local function onCall(method, remote, args)
    local name = REMOTES_BY_INST[remote]
    if not name then
        registerRemote(remote)
        name = REMOTES_BY_INST[remote]
    end
    LAST = { name = name, args = args, method = method, t = os.clock() }
    local line = ("%s(%s)"):format(method, argsToString(args))
    if CONFIG.overlay then
        pushLog(("%s.%s"):format(name, line))
    end
end

-- 2.1 namecall-хук (основной)
do
    local ok, hookmetamethod = pcall(function() return hookmetamethod end)
    if ok and hookmetamethod then
        local mt = getrawmetatable(game)
        if mt and mt.__namecall then
            local old = mt.__namecall
            setreadonly(mt, false)
            mt.__namecall = newcclosure(function(self, ...)
                local method = getnamecallmethod()
                if (method == "FireServer" or method == "InvokeServer" or method == "Fire")
                    and typeof(self) == "Instance"
                    and (self:IsA("RemoteEvent") or self:IsA("RemoteFunction") or self:IsA("UnreliableRemoteEvent") or self:IsA("BindableEvent") or self:IsA("BindableFunction")) then
                    local args = { ... }
                    pcall(onCall, method, self, args)
                end
                return old(self, ...)
            end)
            setreadonly(mt, true)
            log("namecall hook installed")
        end
    end
end

--==========================================================================
-- 3. ВЫЗОВ РЕМОУТОВ / ПОВТОР / ПОДМЕНА
--==========================================================================
local function fire(name, ...)
    local inst = REMOTES[name]
    if not inst then
        -- попытка найти по короткому имени
        for n, i in pairs(REMOTES) do
            if n:lower() == tostring(name):lower() or n:match("[^%.]+$") == name then
                inst, name = i, n
                break
            end
        end
    end
    if not inst then log("fire: remote not found:", name); return false end
    local ok, err = pcall(function()
        if inst:IsA("RemoteEvent") or inst:IsA("UnreliableRemoteEvent") or inst:IsA("BindableEvent") then
            inst:FireServer(...)
        else
            inst:InvokeServer(...)
        end
    end)
    if not ok then log("fire error:", err); return false end
    return true
end

local function replayLast(transform)
    if not LAST then return false end
    local args = table.clone(LAST.args or {})
    if transform then transform(args) end
    return fire(LAST.name, table.unpack(args))
end


--==========================================================================
-- 4. БЕЗОПАСНЫЙ ПОВТОР С ДЖИТТЕРОМ
--==========================================================================
local repeatConn
local function setRepeat(on)
    CONFIG.repeatEnabled = on and true or false
    if repeatConn then repeatConn:Disconnect(); repeatConn = nil end
    if not CONFIG.repeatEnabled then return end
    repeatConn = RunService.Heartbeat:Connect(function()
        if not CONFIG.repeatEnabled or UNLOADED then return end
        local base = math.max(0.05, tonumber(CONFIG.repeatInterval) or 0.35)
        local jitter = tonumber(CONFIG.repeatJitter) or 0
        local wait = base * (1 + (math.random() * 2 - 1) * jitter)
        if not LAST or (os.clock() - LAST.t) < wait then return end
        local args = table.clone(LAST.args or {})
        fire(LAST.name, table.unpack(args))
        LAST.t = os.clock()
    end)
end

--==========================================================================
-- 5. ИНТЕЛ / МАКРО — ЗАГЛУШКИ ПОД КОНКРЕТНУЮ ИГРУ
--==========================================================================
-- Сюда после дампа ремоутов дописываем реальные вещи, например:
--   Intel.RevealArmies = function() ... end
--   Auto.BuildQueue = function(type, n) fire("Build", type, n) end
-- Пока — универсальные примитивы.
local Intel = {}
local Auto = {}

function Intel.snapshot()
    local snap = {}
    for n, inst in pairs(REMOTES) do snap[n] = inst.ClassName end
    return snap
end


--==========================================================================
-- 6. ОВЕРЛЕЙ (Drawing) + МЕНЮ
--==========================================================================
local DRAWN = {}
local function draw(class, props)
    if not hasDrawing then return nil end
    local ok, obj = pcall(function()
        local o = Drawing.new(class)
        for k, v in pairs(props or {}) do
            pcall(function() o[k] = v end)
        end
        return o
    end)
    if ok and obj then table.insert(DRAWN, obj); return obj end
    return nil
end

local overlayObjs = {}
local menuObjs = {}
local menuOpen = CONFIG.menuVisible

local function buildOverlay()
    if not hasDrawing then return end
    overlayObjs.bg = draw("Square", { Size = Vector2.new(560, 60 + LOG_MAX * 16), Position = Vector2.new(14, 14), Color = Color3.fromRGB(10, 10, 14), Transparency = 0.25, Filled = true, Visible = CONFIG.overlay })
    overlayObjs.title = draw("Text", { Position = Vector2.new(22, 18), Text = "STRAT SPY", Size = 14, Color = Color3.fromRGB(120, 255, 160), Visible = CONFIG.overlay })
    overlayObjs.lines = {}
    for i = 1, LOG_MAX do
        overlayObjs.lines[i] = draw("Text", { Position = Vector2.new(22, 20 + i * 16), Text = "", Size = 12, Color = Color3.fromRGB(230, 230, 230), Visible = CONFIG.overlay })
    end
end

local function updateOverlay()
    if not hasDrawing or not overlayObjs.bg then return end
    local vis = CONFIG.overlay
    overlayObjs.bg.Visible = vis
    overlayObjs.title.Visible = vis
    overlayObjs.title.Text = ("STRAT SPY%s  |  remotes=%d  last=%s(%s)"):format(
        CONFIG.tamperArmed and " [TAMPER]" or "",
        (function() local n=0 for _ in pairs(REMOTES) do n+=1 end return n end)(),
        LAST and LAST.name or "-", LAST and LAST.method or "")
    for i = 1, LOG_MAX do
        local t = overlayObjs.lines[i]
        t.Visible = vis
        local line = LOG_LINES[i]
        if line then
            if CONFIG.overlayFilter ~= "" and not line:lower():find(CONFIG.overlayFilter:lower(), 1, true) then
                t.Text = ""
            else
                t.Text = line:sub(1, 96)
            end
        else
            t.Text = ""
        end
    end
end

local function buildMenu()
    if not hasDrawing then return end
    local x, y, w, h = 600, 80, 300, 30 + 6 * 24 + 24
    menuObjs.bg = draw("Square", { Size = Vector2.new(w, h), Position = Vector2.new(x, y), Color = Color3.fromRGB(18, 18, 24), Transparency = 0.15, Filled = true, Visible = menuOpen })
    menuObjs.title = draw("Text", { Position = Vector2.new(x + 10, y + 6), Text = "STRAT MENU (F1)", Size = 14, Color = Color3.fromRGB(120, 200, 255), Visible = menuOpen })
    menuObjs.rows = {}
    local rows = {
        { label = "Overlay (F2)", get = function() return CONFIG.overlay end, toggle = function() CONFIG.overlay = not CONFIG.overlay; saveConfig() end },
        { label = "AutoRepeat last packet (F3)", get = function() return CONFIG.repeatEnabled end, toggle = function() setRepeat(not CONFIG.repeatEnabled); saveConfig() end },
        { label = "Tamper last packet numbers", get = function() return CONFIG.tamperArmed == true end, toggle = function() CONFIG.tamperArmed = not CONFIG.tamperArmed end, action = function() CONFIG.tamperArmed = false end },
        { label = "Replay last packet (F4)", get = function() return false end, toggle = function() replayLast(nil) end },
        { label = "Unload (F5)", get = function() return false end, toggle = function() UNLOADED = true end },
    }
    for i, r in ipairs(rows) do
        local yy = y + 30 + (i - 1) * 24
        menuObjs.rows[i] = {
            rect = draw("Square", { Size = Vector2.new(w - 16, 22), Position = Vector2.new(x + 8, yy), Color = Color3.fromRGB(30, 30, 40), Transparency = 0.3, Filled = true, Visible = menuOpen }),
            text = draw("Text", { Position = Vector2.new(x + 16, yy + 3), Text = "", Size = 12, Color = Color3.fromRGB(230, 230, 230), Visible = menuOpen }),
            data = r,
        }
    end
end

local function redrawMenu()
    if not hasDrawing or not menuObjs.bg then return end
    menuObjs.bg.Visible = menuOpen
    menuObjs.title.Visible = menuOpen
    for i, r in ipairs(menuObjs.rows or {}) do
        r.rect.Visible = menuOpen
        r.text.Visible = menuOpen
        local on = r.data.get()
        r.text.Text = (on and "[ON]  " or "[off] ") .. r.data.label
        r.text.Color = on and Color3.fromRGB(120, 255, 160) or Color3.fromRGB(200, 200, 200)
    end
end

buildOverlay()
buildMenu()

UserInputService.InputBegan:Connect(function(input, gpe)
    if gpe or UNLOADED then return end
    if input.KeyCode == Enum.KeyCode.F1 then
        menuOpen = not menuOpen; CONFIG.menuVisible = menuOpen; saveConfig()
    elseif input.KeyCode == Enum.KeyCode.F2 then
        CONFIG.overlay = not CONFIG.overlay; saveConfig()
    elseif input.KeyCode == Enum.KeyCode.F3 then
        setRepeat(not CONFIG.repeatEnabled); saveConfig()
    elseif input.KeyCode == Enum.KeyCode.F4 then
        replayLast(nil)
    elseif input.KeyCode == Enum.KeyCode.F5 then
        UNLOADED = true
    end
end)

-- клики по меню
local menuX, menuY, menuW = 600, 80, 300
UserInputService.InputBegan:Connect(function(input, _gpe)
    if menuOpen and hasDrawing and input.UserInputType == Enum.UserInputType.MouseButton1 then
        local pos = UserInputService:GetMouseLocation()
        local idx = math.floor((pos.Y - menuY - 30) / 24) + 1
        if idx >= 1 and idx <= 5 and pos.X >= menuX and pos.X <= menuX + menuW then
            local rows = { "overlay", "repeat", "tamper", "replay", "unload" }
            local what = rows[idx]
            if what == "overlay" then CONFIG.overlay = not CONFIG.overlay; saveConfig()
            elseif what == "repeat" then setRepeat(not CONFIG.repeatEnabled); saveConfig()
            elseif what == "tamper" then CONFIG.tamperArmed = not CONFIG.tamperArmed
            elseif what == "replay" then replayLast(nil)
            elseif what == "unload" then UNLOADED = true
            end
        end
    end
end)

--==========================================================================
-- 7. ГЛАВНЫЙ ЦИКЛ
--==========================================================================
CONNECTIONS[#CONNECTIONS + 1] = RunService.RenderStepped:Connect(function()
    if UNLOADED then
        for _, o in ipairs(DRAWN) do pcall(function() o:Remove() end) end
        table.clear(DRAWN)
        return
    end
    updateOverlay()
    redrawMenu()
end)

--==========================================================================
-- 8. ЭКСПОРТ В getgenv()
--==========================================================================
ENV.Strat = {
    remotes = REMOTES,
    log = LOG_LINES,
    fire = fire,
    replayLast = replayLast,
    setRepeat = setRepeat,
    tamperValues = function(v) CONFIG.tamperValue = v end,
    dump = function()
        local out = {}
        for n, i in pairs(REMOTES) do out[#out + 1] = n .. " [" .. i.ClassName .. "]" end
        table.sort(out)
        return table.concat(out, "\n")
    end,
    unload = function() UNLOADED = true end,
}
log(("ready: remotes=%d, drawing=%s, fs=%s"):format((function() local n=0 for _ in pairs(REMOTES) do n+=1 end return n end)(), tostring(hasDrawing), tostring(canFs)))
log("hotkeys: F1 menu, F2 overlay, F3 auto-repeat last packet, F4 replay last, F5 unload")
