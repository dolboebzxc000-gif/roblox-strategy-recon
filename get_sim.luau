-- get_sim.luau — достаёт живой клиентский Simulation (MatchController.sim) из PlayerScripts.
-- MatchController сидит в апвалью колбэка Turns.OnClientEvent, поэтому берём оттуда.

local RS = game:GetService("ReplicatedStorage")
local lp = game:GetService("Players").LocalPlayer

local function find()
    local conns = getconnections(RS.Remotes.Turns.OnClientEvent)
    for _, c in ipairs(conns) do
        local ok, up = pcall(function() return debug.getupvalue(c.Function, 1) end)
        if ok and type(up) == "table" and up.sim and up.mirror then
            return up
        end
    end
    return nil
end

local mc = find()
assert(mc, "MatchController not found")

local H = {}
H.mc = mc
H.sim = mc.sim
H.mirror = mc.mirror

function H.refresh()
    local nat = lp:GetAttribute("NationId")
    H.me = nat
    H.nation = nat and mc.sim.nations[nat] or nil
    return H.nation
end
H.refresh()

function H.ownerOf(tile) return mc.sim:ownerOf(tile) end
function H.isLand(tile) return mc.sim:isLand(tile) end
function H.size() return mc.sim.size end

-- Найдите свой первый тайл (для Build/Attack).
function H.myTiles(limit)
    local sim, me = mc.sim, H.me
    local out = {}
    if not me then return out end
    for t = 0, sim.size - 1 do
        if sim:ownerOf(t) == me then
            out[#out + 1] = t
            if limit and #out >= limit then break end
        end
    end
    return out
end

function H.sendIntent(id, ...)
    RS.Remotes.Intent:FireServer(id, ...)
end

return H
