---🟦 Server
---Requests originate only from the local console; client replies never execute code.
local pending = {}
local ready_players = {}
local hello_times = {}
local session = tostring(Server.GetTime()) .. ":" .. tostring(math.random(1, 2147483647))
Console.Log("Readiness reset")

---🟦 Server
---@param request_id string
---@param reply table
local function Reply(request_id, reply)
    local encoded = JSON.stringify(reply)
    if #encoded > 16384 then
        encoded = JSON.stringify({ ok = false, error = "WebUI reply exceeds transport limit" })
    end
    Console.Log("RESPONSE %s %s", request_id, encoded)
end

Events.SubscribeRemote("Middleware:Hello", function(player)
    local now = Server.GetTime()
    if not Middleware.ShouldChallenge(hello_times[player], now) then
        return
    end
    hello_times[player] = now
    Events.CallRemote("Middleware:Challenge", player, Reliability.Reliable, session)
end)
Events.SubscribeRemote("Middleware:Ready", function(player, client_session)
    if not Middleware.ShouldMarkReady(session, client_session, ready_players[player]) then
        return
    end
    ready_players[player] = true
    Console.Log("Player ready: %s (ID: %d)", player:GetName(), player:GetID())
end)
Player.Subscribe("Destroy", function(player)
    ready_players[player] = nil
    hello_times[player] = nil
end)

Console.RegisterCommand("middleware_webui", function(encoded)
    local request = Middleware.DecodeRequest(encoded)
    if not request or not Middleware.IsValidRequest(request) then
        Console.Error("Invalid middleware WebUI request")
        return
    end
    if pending[request.id] then
        Reply(request.id, { ok = false, error = "Duplicate request ID" })
        return
    end
    local target = nil
    for _, player in pairs(Player.GetPairs()) do
        if player:GetID() == request.player then
            target = player
            break
        end
    end
    if not target or not ready_players[target] then
        Reply(request.id, { ok = false, error = "Player missing or middleware client not ready" })
        return
    end
    local count = 0
    for _ in pairs(pending) do
        count = count + 1
    end
    if count >= 32 then
        Reply(request.id, { ok = false, error = "Too many pending WebUI requests" })
        return
    end
    local entry = { player = target }
    pending[request.id] = entry
    entry.timer = Timer.SetTimeout(function()
        if pending[request.id] == entry then
            pending[request.id] = nil
            Reply(request.id, { ok = false, error = "Client WebUI response timed out" })
        end
    end, 10000)
    Events.CallRemote("Middleware:WebUIRequest", target, Reliability.Reliable, session, request)
end, "Inspect WebUIs through nanos-middleware (development only)")

Events.SubscribeRemote("Middleware:WebUIResult", function(player, client_session, request_id, encoded)
    if client_session ~= session or type(request_id) ~= "string" then
        return
    end
    local entry = pending[request_id]
    if not entry or entry.player ~= player or type(encoded) ~= "string" or #encoded > 16384 then
        return
    end
    local ok, reply = pcall(JSON.parse, encoded)
    if not ok or type(reply) ~= "table" or type(reply.ok) ~= "boolean" then
        return
    end
    Timer.ClearTimeout(entry.timer)
    pending[request_id] = nil
    if not reply.ok and type(reply.error) ~= "string" then
        Reply(request_id, { ok = false, error = "Malformed WebUI error reply" })
    else
        -- Preserve JSON null values, which Lua represents as nil.
        Console.Log("RESPONSE %s %s", request_id, encoded)
    end
end)

local pending_builds = {}

---🟦 Server
---@param request_id string
---@param entry table
function Middleware.ExpireBuildRequest(request_id, entry)
    if pending_builds[request_id] == entry then
        pending_builds[request_id] = nil
    end
end

---🟦 Server
---@param encoded string
function Middleware.VerifyBuilds(encoded)
    local request = Middleware.DecodeRequest(encoded)
    if not request or not Middleware.IsValidBuildRequest(request) then
        Console.Error("Invalid middleware build request")
        return
    end
    if pending_builds[request.id] then
        return
    end
    local count = 0
    for _ in pairs(pending_builds) do
        count = count + 1
    end
    if count >= 32 then
        Console.Error("Too many pending build requests")
        return
    end
    local entry = { Builds = request.builds, Players = {} }
    pending_builds[request.id] = entry
    for _, player in pairs(Player.GetPairs()) do
        if ready_players[player] then
            entry.Players[player] = true
            Events.CallRemote("Middleware:BuildRequest", player, Reliability.Reliable, session, request)
        end
    end
    local function ExpireRequest()
        Middleware.ExpireBuildRequest(request.id, entry)
    end
    entry.Timer = Timer.SetTimeout(ExpireRequest, 10000)
end

---🟦 Server
---@param player Player
---@param client_session string
---@param request_id string
---@param encoded string
function Middleware.HandleBuildResult(player, client_session, request_id, encoded)
    if client_session ~= session or type(request_id) ~= "string" or type(encoded) ~= "string" or #encoded > 16000 then
        return
    end
    local entry = pending_builds[request_id]
    if not entry or not entry.Players[player] then
        return
    end
    entry.Players[player] = nil
    local ok, builds = pcall(JSON.parse, encoded)
    if not ok or type(builds) ~= "table" then
        Console.Error("Build verification failed: %s (ID: %d)", request_id, player:GetID())
        return
    end
    for name, content in pairs(entry.Builds) do
        if builds[name] ~= content then
            Console.Error("Build verification failed: %s package %s (ID: %d)", request_id, name, player:GetID())
            return
        end
    end
    Console.Log("Builds verified: %s (ID: %d)", request_id, player:GetID())
end

Console.RegisterCommand("middleware_verify_builds", Middleware.VerifyBuilds, "Verify downloaded session package builds")
Events.SubscribeRemote("Middleware:BuildResult", Middleware.HandleBuildResult)
