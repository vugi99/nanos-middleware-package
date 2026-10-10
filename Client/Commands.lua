---🟧 Client
---@param server_session string
---@param request_id string
---@param code string
function Middleware.Diagnostics.HandleClientLuaRequest(server_session, request_id, code)
    if server_session ~= Middleware.GetRuntimeSession() or type(request_id) ~= "string"
        or #request_id ~= 32 or request_id:find("[^a-f0-9]") or type(code) ~= "string" or #code > 8192 then
        return
    end
    local success, result, error_code = Middleware.Diagnostics.EvalSnippet(code, "client_lua")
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
    Events.CallRemote("Middleware:ClientLuaResult", Reliability.Reliable,
        server_session, request_id, success, bounded_output, truncated, error_code)
end

Events.SubscribeRemote("Middleware:RunClientLua", Middleware.Diagnostics.HandleClientLuaRequest)
