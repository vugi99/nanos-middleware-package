---🟦 Server
local requests = {}

---🟦 Server
---@param request_id string
---@param report table
function Middleware.Diagnostics.ExpireCommand(request_id, report)
    if requests[request_id] ~= report then
        return
    end
    if report.Pending and not report.Completed then
        report.Failed = true
        report.Error = "Client diagnostic timed out; missing replies remain unverified"
        Middleware.Diagnostics.FinishCommand(report)
    end
    requests[request_id] = nil
end

---🟦 Server
---@param encoded string
function Middleware.Diagnostics.HandleCommandRequest(encoded)
    local request = Middleware.DecodeRequest(encoded)
    if not request or not Middleware.Diagnostics.IsValidCommandRequest(request) then
        Console.Error("Invalid middleware diagnostic request")
        return
    end
    if requests[request.id] then
        return
    end
    local count = 0
    for _ in pairs(requests) do
        count = count + 1
    end
    if count >= 32 then
        local report = { ID = request.id, Command = request.command, Failed = true,
            Error = "Too many pending diagnostic requests", Output = {} }
        Middleware.Diagnostics.FinishCommand(report)
        return
    end
    local report = Middleware.Diagnostics.RunCommand(request.command, request.args, request.id, request.package)
    requests[request.id] = report
    if not report.Timer then
        local function ExpireRequest()
            Middleware.Diagnostics.ExpireCommand(request.id, report)
        end
        report.Timer = Timer.SetTimeout(ExpireRequest, 10000)
    end
end

---🟦 Server
---@param code string
---@param target Player|nil
function Middleware.Diagnostics.DispatchClientLua(code, target)
    local report = Middleware.Diagnostics.GetCommandReport()
    if not report then
        -- Direct API callers also receive a correlated command lifecycle.
        Middleware.Diagnostics.RunCommand("client_lua_run", { target and tostring(target:GetID()) or "all", code })
        return
    end
    local players = target and { target } or Player.GetPairs()
    report.Players = {}
    report.Replies = {}
    report.Remaining = 0
    for _, player in pairs(players) do
        if not Middleware.IsPlayerReady(player) then
            Middleware.Diagnostics.Error("Player %d is not middleware-ready", player:GetID())
            return
        end
        report.Players[player] = true
        report.Remaining = report.Remaining + 1
    end
    if report.Remaining == 0 or report.Remaining > 16 then
        Middleware.Diagnostics.Error("Client diagnostics require 1..16 ready players")
        return
    end
    report.Pending = true
    requests[report.ID] = report
    local function ExpireClientRequest()
        Middleware.Diagnostics.ExpireCommand(report.ID, report)
    end
    report.Timer = Timer.SetTimeout(ExpireClientRequest, 10000)
    for player in pairs(report.Players) do
        Events.CallRemote("Middleware:RunClientLua", player, Reliability.Reliable,
            Middleware.GetRuntimeSession(), report.ID, code, report.Package)
    end
end

---🟦 Server
---Validates and applies one client diagnostic reply to its pending report.
---Rejects stale sessions, unknown or mismatched reports, foreign players,
---duplicate replies and malformed payloads.
---@param report table|nil Pending report looked up by request ID
---@param player Player Reporting player
---@param client_session string
---@param request_id string
---@param success boolean
---@param result string
---@param client_truncated boolean|nil
---@param error_code string|nil
---@return boolean accepted
function Middleware.Diagnostics.AcceptClientLuaReply(report, player, client_session, request_id, success, result, client_truncated, error_code)
    if client_session ~= Middleware.GetRuntimeSession() or type(request_id) ~= "string" then
        return false
    end
    if not report or report.ID ~= request_id or report.Completed or not report.Players or not report.Players[player]
        or type(success) ~= "boolean" or type(result) ~= "string" or #result > 8192 then
        return false
    end
    report.Players[player] = nil
    report.Remaining = report.Remaining - 1
    local output, truncated = Middleware.Diagnostics.BoundedText(result, 512)
    local reply_code = not success and ((error_code == "LUA_COMPILE_ERROR" or error_code == "PACKAGE_NOT_LOADED")
        and error_code or "LUA_RUNTIME_ERROR") or nil
    table.insert(report.Replies, { player = player:GetID(), ok = success, output = output, code = reply_code })
    report.Truncated = report.Truncated or truncated or client_truncated == true
    report.Failed = report.Failed or not success
    if not success then
        report.Error = report.Error or output
        if reply_code == "LUA_COMPILE_ERROR" or not report.ErrorCode then
            report.ErrorCode = reply_code
        end
    end
    Console.Log("ClientLuaResult %s player=%d ok=%s %s", request_id, player:GetID(), tostring(success), JSON.stringify({ output = output }))
    if report.Remaining == 0 then
        table.sort(report.Replies, function(first, second) return first.player < second.player end)
        Middleware.Diagnostics.FinishCommand(report)
    end
    return true
end

---🟦 Server
---@param player Player
---@param client_session string
---@param request_id string
---@param success boolean
---@param result string
---@param client_truncated boolean|nil
---@param error_code string|nil
function Middleware.Diagnostics.HandleClientLuaResult(player, client_session, request_id, success, result, client_truncated, error_code)
    if type(request_id) ~= "string" then
        return
    end
    Middleware.Diagnostics.AcceptClientLuaReply(requests[request_id], player, client_session, request_id,
        success, result, client_truncated, error_code)
end

Console.RegisterCommand("middleware_command", Middleware.Diagnostics.HandleCommandRequest,
    "Run correlated middleware diagnostics with bounded completion reports")
Events.SubscribeRemote("Middleware:ClientLuaResult", Middleware.Diagnostics.HandleClientLuaResult)
