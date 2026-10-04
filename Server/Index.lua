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
---@param builds table<string, string>
---@param players table
---@return table
function Middleware.NewBuildVerification(builds, players)
    local entry = { Builds = builds, Players = {}, PlayerIDs = {}, Remaining = 0, Failed = false }
    for _, player in pairs(players) do
        entry.Players[player] = true
        table.insert(entry.PlayerIDs, player:GetID())
        entry.Remaining = entry.Remaining + 1
    end
    table.sort(entry.PlayerIDs)
    return entry
end

---🟦 Server
---@param entry table
---@param player Player
---@param builds table|nil
---@return string|nil
function Middleware.AcceptBuildReply(entry, player, builds)
    if not entry.Players[player] or entry.Completed then
        return nil
    end
    entry.Players[player] = nil
    entry.Remaining = entry.Remaining - 1
    if type(builds) ~= "table" then
        entry.Failed = true
    else
        for name, content in pairs(entry.Builds) do
            if builds[name] ~= content then
                entry.Failed = true
                break
            end
        end
    end
    if entry.Remaining > 0 then
        return "pending"
    end
    entry.Completed = true
    return entry.Failed and "failed" or "verified"
end

---🟦 Server
---@param request_id string
---@param entry table
function Middleware.ExpireBuildRequest(request_id, entry)
    if pending_builds[request_id] == entry then
        pending_builds[request_id] = nil
        if not entry.Completed then
            local players = {}
            for player in pairs(entry.Players) do
                table.insert(players, player:GetID())
            end
            table.sort(players)
            Console.Error("Build verification failed: %s timeout; pending player IDs: %s", request_id, table.concat(players, ","))
        end
    end
end

---🟦 Server
---@param encoded string
function Middleware.VerifyBuilds(encoded)
    local request = Middleware.DecodeRequest(encoded)
    if not request or not Middleware.IsValidBuildRequest(request) then
        Console.Error("Invalid middleware build request (9000-byte console payload limit)")
        return
    end
    if pending_builds[request.id] then
        Console.Error("Duplicate build request nonce: %s", request.id)
        return
    end
    local count = 0
    for _ in pairs(pending_builds) do
        count = count + 1
    end
    if count >= 32 then
        Console.Error("Build verification failed: %s too many pending requests", request.id)
        return
    end
    local players, found = {}, {}
    for _, player in pairs(Player.GetPairs()) do
        if ready_players[player] then
            table.insert(players, player)
            found[player:GetID()] = true
        end
    end
    if #players == 0 then
        Console.Error("Build verification failed: %s no ready players", request.id)
        return
    end
    if request.players then
        if #players ~= #request.players then
            Console.Error("Build verification failed: %s ready player cohort changed", request.id)
            return
        end
        for _, player_id in ipairs(request.players) do
            if not found[player_id] then
                Console.Error("Build verification failed: %s player %d missing or not ready", request.id, player_id)
                return
            end
        end
    end
    local entry = Middleware.NewBuildVerification(request.builds, players)
    pending_builds[request.id] = entry
    -- Keep the completed entry until expiry as a bounded nonce tombstone.
    entry.Timer = Timer.SetTimeout(function()
        Middleware.ExpireBuildRequest(request.id, entry)
    end, 10000)
    local names = {}
    for name in pairs(request.builds) do
        table.insert(names, name)
    end
    table.sort(names)
    local challenge = { id = request.id, packages = names }
    for _, player in ipairs(players) do
        Events.CallRemote("Middleware:BuildRequest", player, Reliability.Reliable, session, challenge)
    end
end

---🟦 Server
---@param player Player
---@param client_session string
---@param request_id string
---@param encoded string
function Middleware.HandleBuildResult(player, client_session, request_id, encoded)
    if client_session ~= session or type(request_id) ~= "string" then
        return
    end
    local entry = pending_builds[request_id]
    if not entry or not entry.Players[player] then
        return
    end
    local ok, builds = false, nil
    if type(encoded) == "string" and #encoded <= 16000 then
        ok, builds = pcall(JSON.parse, encoded)
    end
    local verdict = Middleware.AcceptBuildReply(entry, player, ok and builds or nil)
    if verdict == "verified" then
        Console.Log("Builds verified: %s (player IDs: %s)", request_id, table.concat(entry.PlayerIDs, ","))
    elseif verdict == "failed" then
        Console.Error("Build verification failed: %s (player IDs: %s)", request_id, table.concat(entry.PlayerIDs, ","))
    elseif entry.Failed then
        Console.Error("Build reply mismatch: %s (player ID: %d)", request_id, player:GetID())
    end
end

Console.RegisterCommand("middleware_verify_builds", Middleware.VerifyBuilds, "Verify downloaded session package builds")
Events.SubscribeRemote("Middleware:BuildResult", Middleware.HandleBuildResult)
