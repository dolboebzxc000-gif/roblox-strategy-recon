-- intel.luau — оверлей полной разведки по живому клиентскому Simulation.
-- Нужен: get_sim.luau (или его копия) с функцией find().

local RS = game:GetService("ReplicatedStorage")
local lp = game:GetService("Players").LocalPlayer
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local function getSim()
    local conns = getconnections(RS.Remotes.Turns.OnClientEvent)
    for _, c in ipairs(conns) do
        local ok, up = pcall(function() return debug.getupvalue(c.Function, 1) end)
        if ok and type(up) == "table" and up.sim and up.mirror then return up end
    end
end

local MC = getSim()
if not MC then error("MatchController.sim not found — матч ещё не начат?") end

local me = function() return lp:GetAttribute("NationId") end

local State = { visible = true }
State.update = function()
    local sim = MC.sim
    local nid = me()
    if not sim or not nid then return "" end
    local meN = sim.nations[nid]
    if not meN then return "" end
    local lines = {}
    lines[#lines+1] = ("%s | tick %d | cred %d | u %d | troops %d | tiles %d"):format(
        tostring(meN.name), sim.tick, meN.credits or 0, meN.uranium or 0, meN.troops or 0, meN.tiles or 0)
    -- топ-наций по земле
    local list = {}
    for id, n in pairs(sim.nations) do
        if n.alive then list[#list+1] = {id=id,name=n.name,troops=n.troops or 0,tiles=n.tiles or 0,credits=n.credits or 0} end
    end
    table.sort(list, function(a,b) return a.tiles > b.tiles end)
    for i = 1, math.min(6, #list) do
        local t = list[i]
        lines[#lines+1] = ("  #%d %s(%d) T=%d L=%d"):format(i, t.name, t.id, t.troops, t.tiles)
    end
    return table.concat(lines, "\n")
end

-- Рисуем Drawing-панель, если доступно
if Drawing and Drawing.new then
    local bg = Drawing.new("Square")
    bg.Filled = true; bg.Color = Color3.fromRGB(10,10,14); bg.Transparency = 0.35
    bg.Position = Vector2.new(20, 20); bg.Size = Vector2.new(360, 130); bg.Visible = false
    local txt = Drawing.new("Text")
    txt.Size = 13; txt.Color = Color3.fromRGB(230,230,230); txt.Position = Vector2.new(28,26); txt.Visible = false
    State.Bind = function()
        return RunService.RenderStepped:Connect(function()
            if not State.visible then bg.Visible = false; txt.Visible = false; return end
            local s = State.update()
            bg.Visible = true; txt.Visible = true; txt.Text = s
        end)
    end
    State.Conn = State.Bind()
    getgenv().IntelVisible = true
    getgenv().IntelToggle = function(v) State.visible = v == nil and not State.visible or v end
    getgenv().IntelState = State
    print("[intel] overlay up")
else
    print("[intel] no Drawing — use getgenv().IntelState.update()")
end

return State
