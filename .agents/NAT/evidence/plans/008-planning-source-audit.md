# Planning source audit: middleware 008

- Captured: 2026-10-16T09:58:43.732332+00:00
- Source revision: `610aa75132ee01c14bb3631b9175a391b0419863`
- Method: local read-only source inspection. Runtime behavior was not executed during planning.
- User inputs: task selection only; existing tickets already contain the requested scope.

## Client/Commands.lua

SHA-256: `6d21df04eadc85d335c1c06f66f6d84cbf4c5c0d92003ebe6c8ca400a9cec76d`

```text
1: ---🟧 Client
2: ---@param server_session string
3: ---@param request_id string
4: ---@param code string
5: ---@param package_name string|nil
6: function Middleware.Diagnostics.HandleClientLuaRequest(server_session, request_id, code, package_name)
7:     if server_session ~= Middleware.GetRuntimeSession() or type(request_id) ~= "string"
8:         or #request_id ~= 32 or request_id:find("[^a-f0-9]") or type(code) ~= "string" or #code > 8192 then
9:         return
10:     end
11:     if package_name ~= nil and (type(package_name) ~= "string" or #package_name == 0 or #package_name > 256) then
12:         return
13:     end
14:     local success, result, error_code = Middleware.Diagnostics.EvalSnippet(code, "client_lua", nil, package_name)
15:     local output = tostring(result)
16:     if success and type(result) == "table" then
17:         output = Middleware.Diagnostics.FormatReturnValues(result)
18:     elseif not success then
19:         Middleware.Diagnostics.ReportClientError(output, LogType.ScriptingError, "command", {
20:             command = "client_lua_run",
21:             execution_id = request_id,
22:         })
23:     end
24:     local bounded_output, truncated = Middleware.Diagnostics.BoundedText(output, 8192)
25:     Events.CallRemote("Middleware:ClientLuaResult", Reliability.Reliable,
26:         server_session, request_id, success, bounded_output, truncated, error_code)
27: end
28:
29: Events.SubscribeRemote("Middleware:RunClientLua", Middleware.Diagnostics.HandleClientLuaRequest)
```

## Server/Commands.lua

SHA-256: `eac7b7d3c5830c249c8acc812f97912a83da1c5c4a069a60eb92d74e0cf9de9d`

```text
90: ---@param client_session string
91: ---@param request_id string
92: ---@param success boolean
93: ---@param result string
94: ---@param client_truncated boolean|nil
95: ---@param error_code string|nil
96: function Middleware.Diagnostics.HandleClientLuaResult(player, client_session, request_id, success, result, client_truncated, error_code)
97:     if client_session ~= Middleware.GetRuntimeSession() or type(request_id) ~= "string" then
98:         return
99:     end
100:     local report = requests[request_id]
101:     if not report or report.Completed or not report.Players or not report.Players[player]
102:         or type(success) ~= "boolean" or type(result) ~= "string" or #result > 8192 then
103:         return
104:     end
105:     report.Players[player] = nil
106:     report.Remaining = report.Remaining - 1
107:     local output, truncated = Middleware.Diagnostics.BoundedText(result, 512)
108:     local reply_code = not success and ((error_code == "LUA_COMPILE_ERROR" or error_code == "PACKAGE_NOT_LOADED")
109:         and error_code or "LUA_RUNTIME_ERROR") or nil
110:     table.insert(report.Replies, { player = player:GetID(), ok = success, output = output, code = reply_code })
111:     report.Truncated = report.Truncated or truncated or client_truncated == true
112:     report.Failed = report.Failed or not success
113:     if not success then
114:         report.Error = report.Error or output
115:         if reply_code == "LUA_COMPILE_ERROR" or not report.ErrorCode then
116:             report.ErrorCode = reply_code
117:         end
118:     end
119:     Console.Log("ClientLuaResult %s player=%d ok=%s %s", request_id, player:GetID(), tostring(success), JSON.stringify({ output = output }))
120:     if report.Remaining == 0 then
121:         table.sort(report.Replies, function(first, second) return first.player < second.player end)
122:         Middleware.Diagnostics.FinishCommand(report)
123:     end
124: end
125:
126: Console.RegisterCommand("middleware_command", Middleware.Diagnostics.HandleCommandRequest,
127:     "Run correlated middleware diagnostics with bounded completion reports")
128: Events.SubscribeRemote("Middleware:ClientLuaResult", Middleware.Diagnostics.HandleClientLuaResult)
```

## Shared/Collider.lua

SHA-256: `26b64813cc522f1e5ca4765a178b56eb63440c88c41e234efa6b25271bbdc2a3`

```text
1: ---🟨 Shared
2: return {
3:     ClientTestTimeout = 30000,
4:     Server = { "Server/Tests/*.lua" },
5:     Client = { "Client/Tests/*.lua" },
6: }
```
