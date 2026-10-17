---🟨 Shared
local commands = {}
local current_report = nil
local sequence = 0

---🟨 Shared
---Keep byte bounds without emitting invalid UTF-8 into JSON reports.
---@param value string
---@param limit integer
---@return string text
---@return boolean truncated
function Middleware.Diagnostics.BoundedText(value, limit)
    local text = value:sub(1, limit)
    local valid, invalid_at = utf8.len(text)
    if not valid then
        text = text:sub(1, invalid_at - 1)
    end
    return text, #text < #value
end

---🟨 Shared
---@return string
function Middleware.Diagnostics.NewCommandID()
    sequence = sequence + 1
    return string.format("%016x%016x", sequence, math.random(1, 2147483647))
end

---🟨 Shared
---@return table|nil
function Middleware.Diagnostics.GetCommandReport()
    return current_report
end

---🟨 Shared
---@param report table
function Middleware.Diagnostics.FinishCommand(report)
    if report.Completed then
        return
    end
    report.Completed = true
    local result = { id = report.ID, command = report.Command, ok = not report.Failed,
        status = report.Failed and "failed" or "completed", output = table.concat(report.Output, "\n"),
        truncated = report.Truncated == true, clients = report.Replies }
    if report.Failed then
        result.error = report.Error or "Diagnostic command failed"
        result.code = report.ErrorCode or "COMMAND_FAILED"
    end
    Console.Log("COMMAND_END %s %s", report.ID, JSON.stringify(result))
end

---🟨 Shared
---Attach a stable failure code to the active synchronous evaluation.
---@param code string
function Middleware.Diagnostics.MarkEvaluationFailure(code)
    if current_report then
        current_report.ErrorCode = code
    end
end

---🟨 Shared
---@param level string
---@param format string
---@param ... any
function Middleware.Diagnostics.Output(level, format, ...)
    local message = string.format(format, ...)
    if current_report then
        local remaining = 4096 - current_report.Bytes
        if remaining > 0 then
            local text, truncated = Middleware.Diagnostics.BoundedText(message, remaining)
            table.insert(current_report.Output, text)
            current_report.Bytes = current_report.Bytes + #text + 1
            current_report.Truncated = current_report.Truncated or truncated
        end
        if #message > remaining then
            current_report.Truncated = true
        end
        if level == "error" then
            current_report.Failed = true
            current_report.Error = Middleware.Diagnostics.BoundedText(message, 1024)
        end
    end
    if level == "error" then
        Console.Error("%s", message)
    elseif level == "warn" then
        Console.Warn("%s", message)
    else
        Console.Log("%s", message)
    end
end

---🟨 Shared
---@param ... any
function Middleware.Diagnostics.Log(...)
    Middleware.Diagnostics.Output("log", ...)
end

---🟨 Shared
---@param ... any
function Middleware.Diagnostics.Error(...)
    Middleware.Diagnostics.Output("error", ...)
end

---🟨 Shared
---@param ... any
function Middleware.Diagnostics.Warn(...)
    Middleware.Diagnostics.Output("warn", ...)
end

---🟨 Shared
---@param name string
---@param args table
---@param request_id string|nil
---@param package_name string|nil
---@return table
function Middleware.Diagnostics.RunCommand(name, args, request_id, package_name)
    local report = { ID = request_id or Middleware.Diagnostics.NewCommandID(), Command = name,
        Output = {}, Bytes = 0, Failed = false, Package = package_name }
    Console.Log("COMMAND_BEGIN %s %s", report.ID, name)
    local previous = current_report
    current_report = report
    local function Invoke()
        local handler = commands[name]
        if not handler then
            error("Unknown middleware diagnostic command: " .. tostring(name))
        end
        if (name == "lua_run" or name == "client_lua_run" or name == "dump_table"
                or name == "dump_special" or name == "client_dump_special")
                and (#args == 0 or table.concat(args, " "):match("^%s*$")) then
            error("Diagnostic command requires code or an expression")
        end
        handler(table.unpack(args))
    end
    local ok, error_text = xpcall(Invoke, debug.traceback)
    if not ok then
        Middleware.Diagnostics.Error("%s", tostring(error_text))
    end
    current_report = previous
    if not report.Pending then
        Middleware.Diagnostics.FinishCommand(report)
    end
    return report
end

---🟨 Shared
---@param name string
---@param callback function
---@param description string|nil
---@param parameters table|nil
function Middleware.Diagnostics.RegisterCommand(name, callback, description, parameters)
    commands[name] = callback
    local function HandleCommand(...)
        Middleware.Diagnostics.RunCommand(name, { ... })
    end
    Console.RegisterCommand(name, HandleCommand, description, parameters)
end

---🟨 Shared
---@param request any
---@return boolean
function Middleware.Diagnostics.IsValidCommandRequest(request)
    if type(request) ~= "table" or type(request.id) ~= "string" or #request.id ~= 32
        or request.id:find("[^a-f0-9]") or type(request.command) ~= "string"
        or #request.command > 64 or not request.command:match("^[%w_]+$")
        or type(request.args) ~= "table" or #request.args > 32 then
        return false
    end
    if request.package ~= nil and (type(request.package) ~= "string" or #request.package == 0
        or #request.package > 256 or (request.command ~= "lua_run" and request.command ~= "client_lua_run")) then
        return false
    end
    local bytes = 0
    for index, value in pairs(request.args) do
        if type(index) ~= "number" or index % 1 ~= 0 or index < 1 or index > #request.args
            or type(value) ~= "string" then
            return false
        end
        bytes = bytes + #value
    end
    return bytes <= 8192
end
