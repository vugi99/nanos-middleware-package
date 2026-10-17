---🟧 Client
---Native client-to-server remote call captured at package load, before arbitrary
---diagnostic bodies run. The diagnostic result must not be resolved through the
---mutable public Events.CallRemote entry: an evaluated probe can replace that
---entry and would otherwise remove the reply path while the manager waits for its
---correlated result (task 008).
local NativeCallRemote = Events.CallRemote
---Reliability captured with the callable so a replaced enum cannot reroute replies.
local NativeReliable = Reliability.Reliable
---Maximum length of a retained transport-failure diagnostic.
local REPLY_FAILURE_MAX_LEN = 512
---Bounded record of the last reply the transport rejected (nil when none).
local reply_failure = nil

---🟧 Client
---Optional transport override for the client regressions. Production keeps nil so
---the private reply path always uses the function captured at package load.
---@type function|nil
Middleware.Diagnostics.ClientReplySender = nil

---🟧 Client
---Sends one diagnostic envelope through the middleware-owned transport.
---@param event_name string
---@param ... any
---@return boolean sent
---@return string|nil failure_reason
local function SendThroughOwnedTransport(event_name, ...)
    local sender = Middleware.Diagnostics.ClientReplySender or NativeCallRemote
    local ok, err = pcall(sender, event_name, NativeReliable, ...)
    if ok then
        return true, nil
    end
    return false, tostring(err)
end

---🟧 Client
---Retains one bounded request/session-tagged transport failure so probes and
---operators can see why a correlated reply never left the client.
---@param request_id string
---@param server_session string
---@param reason string
local function RecordReplyFailure(request_id, server_session, reason)
    local text = Middleware.Diagnostics.BoundedText(reason, REPLY_FAILURE_MAX_LEN)
    reply_failure = {
        request_id = request_id,
        session = server_session,
        error = text,
    }
    Middleware.Diagnostics.Error("Client diagnostic reply for request %s could not be sent: %s",
        request_id, text)
end

---🟧 Client
---Returns the last retained reply-transport failure, if any.
---@return table|nil failure
function Middleware.Diagnostics.GetClientReplyFailure()
    return reply_failure
end

---🟧 Client
---Attempts one bounded error notice over the same owned transport. The public
---error channel resolves through the shadowed lookup too, so the notice uses the
---captured callable; delivery stays unverified until the server correlates a
---reply, and the server's bounded timeout remains the failure contract.
---@param request_id string
---@param reason string
local function NotifyReplyFailure(request_id, reason)
    local entry = Middleware.Diagnostics.CreateClientErrorEntry(
        "client_lua_run reply unavailable: " .. reason, LogType.ScriptingError, "command",
        { command = "client_lua_run", execution_id = request_id })
    local envelope = {
        version = 1,
        sent_at_ms = math.floor(Client.GetTime()),
        entries = { entry },
    }
    local valid, clean = Middleware.Diagnostics.ValidateClientErrorEnvelope(envelope)
    if valid and clean then
        SendThroughOwnedTransport("Middleware:ClientError", clean)
    end
end

---🟧 Client
---Sends the correlated result of a client diagnostic through the middleware-owned
---transport. Returns false and retains a bounded diagnostic when the transport
---rejects the reply.
---@param server_session string
---@param request_id string
---@param success boolean
---@param output string
---@param truncated boolean
---@param error_code string|nil
---@return boolean sent
function Middleware.Diagnostics.SendClientLuaResult(server_session, request_id, success, output, truncated, error_code)
    local sent, reason = SendThroughOwnedTransport("Middleware:ClientLuaResult",
        server_session, request_id, success, output, truncated, error_code)
    if sent then
        return true
    end
    local failure_reason = reason or "unknown transport error"
    RecordReplyFailure(request_id, server_session, failure_reason)
    NotifyReplyFailure(request_id, failure_reason)
    return false
end

---🟧 Client
---@param server_session string
---@param request_id string
---@param code string
---@param package_name string|nil
function Middleware.Diagnostics.HandleClientLuaRequest(server_session, request_id, code, package_name)
    if server_session ~= Middleware.GetRuntimeSession() or type(request_id) ~= "string"
        or #request_id ~= 32 or request_id:find("[^a-f0-9]") or type(code) ~= "string" or #code > 8192 then
        return
    end
    if package_name ~= nil and (type(package_name) ~= "string" or #package_name == 0 or #package_name > 256) then
        return
    end
    local success, result, error_code = Middleware.Diagnostics.EvalSnippet(code, "client_lua", nil, package_name)
    local output = tostring(result)
    if success and type(result) == "table" then
        output = Middleware.Diagnostics.FormatReturnValues(result)
    elseif not success then
        Middleware.Diagnostics.ReportClientError(output, LogType.ScriptingError, "command", {
            command = "client_lua_run",
            execution_id = request_id,
        })
    end
    local bounded_output, truncated = Middleware.Diagnostics.BoundedText(output, 8192)
    Middleware.Diagnostics.SendClientLuaResult(server_session, request_id, success, bounded_output, truncated, error_code)
end

Events.SubscribeRemote("Middleware:RunClientLua", Middleware.Diagnostics.HandleClientLuaRequest)
