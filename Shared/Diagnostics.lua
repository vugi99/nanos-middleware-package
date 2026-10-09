-- Shared/Index.lua
-- Initialize modular subspace on the global table (PascalCase)
Middleware.Diagnostics = {}

---Recursively copies a table or object including metatable properties into a clean primitive Lua table.
---Uses next() to iterate over raw keys and traverses getmetatable() if present.
---Handles circular references safely.
---@param obj any The table, object, or value to copy/inspect.
---@param seen table|nil Cache of visited tables to prevent infinite recursion.
---@return any Clean printable representation.
function Middleware.Diagnostics.DumpTableSpecial(obj, seen)
    if obj == nil then
        return "nil"
    end

    seen = seen or {}
    local obj_type = type(obj)

    if obj_type ~= "table" and obj_type ~= "userdata" then
        return tostring(obj)
    end

    if seen[obj] then
        return "<circular reference>"
    end

    local result = {}
    seen[obj] = result

    -- Handle Nanos Class / Entity instance specially
    if obj_type == "userdata" or (type(obj) == "table" and type(obj.GetID) == "function") then
        result["__type"] = tostring(obj)
        local common_getters = {
            "GetID", "GetName", "GetHealth", "GetMaxHealth", "GetLocation",
            "GetRotation", "GetScale", "GetVelocity", "GetAsset", "GetType",
            "IsDead", "IsValid"
        }
        for _, getter_name in ipairs(common_getters) do
            if type(obj[getter_name]) == "function" then
                local ok, val = pcall(function() return obj[getter_name](obj) end)
                if ok and val ~= nil then
                    result[getter_name:sub(4)] = Middleware.Diagnostics.DumpTableSpecial(val, seen)
                end
            end
        end
    end

    -- Loop over keys with next()
    local ok, k, v = pcall(next, obj, nil)
    if ok then
        while k ~= nil do
            local key_str = tostring(k)
            result[key_str] = Middleware.Diagnostics.DumpTableSpecial(v, seen)
            local next_ok, next_k, next_v = pcall(next, obj, k)
            if not next_ok then break end
            k, v = next_k, next_v
        end
    end

    -- Check metatable if present
    local mt = getmetatable(obj)
    if mt then
        result["__metatable"] = {}
        if type(mt) == "table" then
            local mt_ok, mt_k, mt_v = pcall(next, mt, nil)
            if mt_ok then
                while mt_k ~= nil do
                    local mt_key_str = tostring(mt_k)
                    if mt_k ~= "__index" or type(mt.__index) == "table" then
                        result["__metatable"][mt_key_str] = tostring(mt_v)
                    end
                    local next_ok, next_k, next_v = pcall(next, mt, mt_k)
                    if not next_ok then break end
                    mt_k, mt_v = next_k, next_v
                end
            end
        else
            result["__metatable"] = tostring(mt)
        end
    end

    return result
end

---Formats any value (including complex tables/objects) into a readable string representation.
---@param val any Value to format.
---@return string Formatted string output.
function Middleware.Diagnostics.FormatDumpSpecial(val)
    local cleaned = Middleware.Diagnostics.DumpTableSpecial(val)
    if type(cleaned) == "table" then
        if NanosTable and type(NanosTable.Dump) == "function" then
            return NanosTable.Dump(cleaned)
        end
    end
    return tostring(val)
end

---🟨 Shared
---Finds a player by engine ID, iterating with pairs() (native GetPairs()
---returns a live iterator table that ipairs() cannot traverse).
---@param players table Entities table from Player.GetPairs()
---@param target_id integer Engine player ID
---@return Player|nil player
function Middleware.Diagnostics.FindPlayerById(players, target_id)
    for _, player in pairs(players) do
        if player:GetID() == target_id then
            return player
        end
    end
    return nil
end

---🟨 Shared
---Serializes a chunk's return values for console output. A single value is
---stringified (tables/userdata via FormatDumpSpecial); multiple values are
---serialized as a packed list (table.pack preserves nil holes; the packed
---table's `n` field also appears in the dump, which is acceptable).
---@param ret_vals table Packed values from table.pack(chunk())
---@return string serialized
function Middleware.Diagnostics.FormatReturnValues(ret_vals)
    if ret_vals.n == 1 then
        local first_val = ret_vals[1]
        if type(first_val) == "table" or type(first_val) == "userdata" then
            return Middleware.Diagnostics.FormatDumpSpecial(first_val)
        end
        return tostring(first_val)
    elseif ret_vals.n > 1 then
        return Middleware.Diagnostics.FormatDumpSpecial(ret_vals)
    end
    return "OK (No return value)"
end

---🟨 Shared
---Formats the connected players as "ID (Name)" pairs for the not-found error.
---Iterates with pairs() (native GetPairs() results are live iterators, see
---task 001) and sorts numerically by ID.
---@param players table Entities table from Player.GetPairs()
---@return string formatted
function Middleware.Diagnostics.FormatPlayerList(players)
    local parts = {}
    for _, player in pairs(players) do
        table.insert(parts, {
            id = player:GetID(),
            text = string.format("%d (%s)", player:GetID(), player:GetName()),
        })
    end
    table.sort(parts, function(a, b) return a.id < b.id end)
    local out = {}
    for _, part in ipairs(parts) do
        table.insert(out, part.text)
    end
    return table.concat(out, ", ")
end

---Minimum interval between forwarded error reports (ms).
local ERROR_COOLDOWN_MS = 5000
---Maximum messages forwarded per flush.
local ERROR_MAX_BATCH = 5
---Maximum pending messages retained in client queue.
local ERROR_MAX_QUEUE = 20
---Aggregate message text budget per envelope (characters/bytes).
local ERROR_MAX_LEN = 2000
---Maximum length of an individual context field (characters/bytes).
local ERROR_MAX_CONTEXT_LEN = 128
---Visible truncation marker.
local ERROR_TRUNCATION_MARKER = " [truncated]"

---🟨 Shared
---Returns the client error-surfacing configuration (cooldown window, batch
---size, queue capacity, message length cap, context length cap). Single source of truth
---shared by the client forwarder, the server throttle and the tests.
---@return table config
function Middleware.Diagnostics.GetErrorConfig()
    return {
        cooldown_ms = ERROR_COOLDOWN_MS,
        max_batch = ERROR_MAX_BATCH,
        max_queue = ERROR_MAX_QUEUE,
        max_len = ERROR_MAX_LEN,
        max_context_len = ERROR_MAX_CONTEXT_LEN,
    }
end

---🟨 Shared
---Maps an engine LogType to its canonical severity string.
---@param log_type LogType
---@return string
function Middleware.Diagnostics.GetCanonicalSeverity(log_type)
    if log_type == LogType.ScriptingError then
        return "ScriptingError"
    elseif log_type == LogType.Fatal then
        return "Fatal"
    end
    return "Error"
end

---Stack of active expected error scopes.
local expected_scope_stack = {}

---🟨 Shared
---Executes a callback inside an explicit expected-error scope.
---Any error reported or captured during this scope is tagged expected=true
---and inherits the supplied context fields.
---Restores parent scope on completion or error.
---@param context table|nil Context fields (scope_id, command, execution_id, package_name)
---@param callback function
---@param ... any Arguments passed to callback
---@return any ... Callback return values
function Middleware.Diagnostics.WithExpectedError(context, callback, ...)
    context = context or {}
    table.insert(expected_scope_stack, context)
    local ret = table.pack(xpcall(callback, debug.traceback, ...))
    table.remove(expected_scope_stack)
    if not ret[1] then
        error(ret[2])
    end
    return table.unpack(ret, 2, ret.n)
end

---🟨 Shared
---Returns the currently active expected error scope context, if any.
---@return table|nil
function Middleware.Diagnostics.GetActiveExpectedScope()
    if #expected_scope_stack > 0 then
        return expected_scope_stack[#expected_scope_stack]
    end
    return nil
end

---@class ClientErrorEntry
---@field text string
---@field severity string
---@field captured_at_ms integer
---@field sequence integer
---@field origin string
---@field expected boolean
---@field truncated boolean
---@field scope_id string|nil
---@field command string|nil
---@field execution_id string|nil
---@field package_name string|nil

local client_error_sequence = 0

---🟨 Shared
---Creates a ClientErrorEntry snapshot from a message and log type.
---@param text string
---@param log_type LogType
---@param origin string|nil Optional origin (defaults to "runtime" or "test" if in expected scope)
---@return ClientErrorEntry entry
function Middleware.Diagnostics.CreateClientErrorEntry(text, log_type, origin)
    client_error_sequence = client_error_sequence + 1
    local now_ms = (Client and Client.GetTime) and Client.GetTime() or ((Server and Server.GetTime) and Server.GetTime() or 0)
    local active_scope = Middleware.Diagnostics.GetActiveExpectedScope()
    local is_expected = (active_scope ~= nil)
    local resolved_origin = origin or (is_expected and "test" or "runtime")

    local entry = {
        text = tostring(text),
        severity = Middleware.Diagnostics.GetCanonicalSeverity(log_type),
        captured_at_ms = math.floor(now_ms),
        sequence = client_error_sequence,
        origin = resolved_origin,
        expected = is_expected,
        truncated = false,
    }

    if active_scope then
        if active_scope.scope_id then entry.scope_id = tostring(active_scope.scope_id) end
        if active_scope.command then entry.command = tostring(active_scope.command) end
        if active_scope.execution_id then entry.execution_id = tostring(active_scope.execution_id) end
        if active_scope.package_name then entry.package_name = tostring(active_scope.package_name) end
    end

    return entry
end

---🟨 Shared
---Validates a single client error entry table.
---@param entry table
---@return boolean ok
---@return table|nil sanitized_entry
function Middleware.Diagnostics.ValidateClientErrorEntry(entry)
    if type(entry) ~= "table" then
        return false, nil
    end
    if type(entry.text) ~= "string" or entry.text == "" or #entry.text > ERROR_MAX_LEN then
        return false, nil
    end
    local sev = entry.severity
    if sev ~= "ScriptingError" and sev ~= "Error" and sev ~= "Fatal" then
        return false, nil
    end
    local cap_ms = entry.captured_at_ms
    if type(cap_ms) ~= "number" or cap_ms < 0 or cap_ms ~= math.floor(cap_ms) then
        return false, nil
    end
    local seq = entry.sequence
    if type(seq) ~= "number" or seq < 0 or seq ~= math.floor(seq) then
        return false, nil
    end
    local origin = entry.origin
    if origin ~= "runtime" and origin ~= "load" and origin ~= "reload"
        and origin ~= "command" and origin ~= "test" and origin ~= "probe" then
        return false, nil
    end
    if type(entry.expected) ~= "boolean" then
        return false, nil
    end

    local clean = {
        text = entry.text,
        severity = sev,
        captured_at_ms = cap_ms,
        sequence = seq,
        origin = origin,
        expected = entry.expected,
        truncated = (entry.truncated == true),
    }

    local allowed_context = {
        execution_id = true,
        command = true,
        scope_id = true,
        package_name = true,
    }
    local context_count = 0
    for k, v in pairs(entry) do
        if allowed_context[k] then
            if type(v) ~= "string" or #v > ERROR_MAX_CONTEXT_LEN then
                return false, nil
            end
            clean[k] = v
            context_count = context_count + 1
        elseif k ~= "text" and k ~= "severity" and k ~= "captured_at_ms"
            and k ~= "sequence" and k ~= "origin" and k ~= "expected"
            and k ~= "truncated" then
            -- Reject unknown keys
            return false, nil
        end
    end
    if context_count > 4 then
        return false, nil
    end

    return true, clean
end

---🟨 Shared
---Validates a versioned client error envelope.
---@param env table
---@return boolean ok
---@return table|nil sanitized_envelope
function Middleware.Diagnostics.ValidateClientErrorEnvelope(env)
    if type(env) ~= "table" then
        return false, nil
    end
    if env.version ~= 1 then
        return false, nil
    end
    local sent_ms = env.sent_at_ms
    if type(sent_ms) ~= "number" or sent_ms < 0 or sent_ms ~= math.floor(sent_ms) then
        return false, nil
    end
    if type(env.entries) ~= "table" then
        return false, nil
    end
    if #env.entries == 0 or #env.entries > ERROR_MAX_BATCH then
        return false, nil
    end

    local sanitized_entries = {}
    for i = 1, #env.entries do
        local ok, clean_entry = Middleware.Diagnostics.ValidateClientErrorEntry(env.entries[i])
        if not ok then
            return false, nil
        end
        table.insert(sanitized_entries, clean_entry)
    end

    return true, {
        version = 1,
        sent_at_ms = sent_ms,
        entries = sanitized_entries,
    }
end

---🟨 Shared
---Formats a structured client error entry for display.
---@param identity string Name and ID of client (e.g. "Alice (ID: 1)")
---@param entry table Validated entry
---@param sent_at_ms integer
---@param received_at_ms integer
---@return string formatted
function Middleware.Diagnostics.FormatClientError(identity, entry, sent_at_ms, received_at_ms)
    local header_label
    if entry.expected then
        header_label = string.format("Expected client diagnostic from %s:", identity)
    elseif entry.origin == "load" or entry.origin == "reload" then
        header_label = string.format("Client %s error from %s:", entry.origin, identity)
    else
        header_label = string.format("Client runtime error from %s:", identity)
    end

    local meta_line = string.format(
        "  [Origin: %s, Severity: %s, Seq: %d, Captured: %d ms (client), Sent: %d ms (client), Received: %d ms (server)]",
        entry.origin, entry.severity, entry.sequence, entry.captured_at_ms, sent_at_ms, received_at_ms
    )

    local context_parts = {}
    if entry.scope_id then table.insert(context_parts, "scope_id=" .. entry.scope_id) end
    if entry.command then table.insert(context_parts, "command=" .. entry.command) end
    if entry.execution_id then table.insert(context_parts, "execution_id=" .. entry.execution_id) end
    if entry.package_name then table.insert(context_parts, "package_name=" .. entry.package_name) end

    local context_line = ""
    if #context_parts > 0 then
        context_line = "\n  [Context: " .. table.concat(context_parts, ", ") .. "]"
    end

    local body_text = tostring(entry.text)
    if entry.truncated then
        body_text = body_text .. ERROR_TRUNCATION_MARKER
    end

    return string.format("%s\n%s%s\n%s", header_label, meta_line, context_line, body_text)
end

---🟨 Shared
---Returns whether an engine log entry must be forwarded to the server.
---Only error-level types are forwarded (narrow error surface, not a full
---log bridge — that is clogs-bridge's role).
---@param log_type LogType Engine log type
---@return boolean forward
function Middleware.Diagnostics.ShouldForwardLogType(log_type)
    return log_type == LogType.Error
        or log_type == LogType.ScriptingError
        or log_type == LogType.Fatal
end

---🟨 Shared
---Rate-limits forwarding: true when the cooldown has elapsed since the last
---flush. Pure function so the bound is unit-testable.
---@param last_flush_ms integer|nil Monotonic ms of the last flush
---@param now_ms integer Current monotonic ms (Client.GetTime()/Server.GetTime())
---@param cooldown_ms integer|nil Cooldown window; defaults to ERROR_COOLDOWN_MS
---@return boolean allowed
function Middleware.Diagnostics.ShouldForwardErrorNow(last_flush_ms, now_ms, cooldown_ms)
    if not last_flush_ms then
        return true
    end
    return (now_ms - last_flush_ms) >= (cooldown_ms or ERROR_COOLDOWN_MS)
end

---🟨 Shared
---Deprecated wrapper for legacy callers. Formats a forwarded client error
---with neutral wording and length capping.
---@deprecated Use FormatDiagnosticEnvelope instead.
---@param player_name string Reporting player's name
---@param message string Engine error text
---@return string formatted
function Middleware.Diagnostics.FormatClientLoadError(player_name, message)
    local text = tostring(message)
    if #text > ERROR_MAX_LEN then
        text = text:sub(1, ERROR_MAX_LEN) .. ERROR_TRUNCATION_MARKER
    end
    return string.format("Client runtime error from %s: %s", player_name, text)
end

---🟨 Shared
---Loads and runs a Lua snippet, returning success + a table.pack'd result list
---(or the error string). Chunk name is used for error messages ("lua_run" /
---"client_lua" — keep the existing names so error text is unchanged).
---@param code_str string Lua code string to execute
---@param chunk_name string Chunk name used by load()
---@return boolean success
---@return table|string result_or_err Packed return values, or error message
---@return string|nil error_code Stable compile/runtime failure code
function Middleware.Diagnostics.EvalSnippet(code_str, chunk_name)
    if not code_str or code_str == "" then
        return false, "Empty code string"
    end

    local required_compile_error = nil
    local native_package = Package
    local function CheckedLoadFile(path)
        local loaded, compiled = pcall(native_package.LoadFile, path)
        if not loaded then
            required_compile_error = tostring(compiled)
            error(required_compile_error)
        end
        local info = type(compiled) == "function" and debug.getinfo(compiled) or nil
        -- Engine 1.158 can return its C loader after logging a compile failure.
        if type(compiled) ~= "function" or (info and info.what == "C") then
            required_compile_error = "Required Lua file could not compile: " .. tostring(path)
            error(required_compile_error)
        end
        return compiled
    end
    local package_api = setmetatable({
        LoadFile = CheckedLoadFile,
        Require = function(path, ...)
            if type(path) == "string" and path:lower():match("%.lua$") then
                CheckedLoadFile(path)
            end
            return native_package.Require(path, ...)
        end,
    }, { __index = function(_, key) return native_package[key] end })
    -- Keep global reads/writes in the usual environment. Only this chunk's
    -- direct Package loading calls use the checked API; imports keep their cache.
    local eval_env = setmetatable({ Package = package_api }, { __index = _ENV,
        __newindex = function(env, key, value)
            if key == "Package" then rawset(env, key, value) else _ENV[key] = value end
        end })
    local chunk, load_err = load(code_str, chunk_name, "t", eval_env)
    if not chunk then
        if Middleware.Diagnostics.MarkEvaluationFailure then
            Middleware.Diagnostics.MarkEvaluationFailure("LUA_COMPILE_ERROR")
        end
        return false, string.format("Syntax Error: %s", tostring(load_err)), "LUA_COMPILE_ERROR"
    end

    local ret_vals = {}
    local success, exec_err = xpcall(function()
        ret_vals = table.pack(chunk())
    end, debug.traceback)
    if not success and required_compile_error and tostring(exec_err):find(required_compile_error, 1, true) then
        if Middleware.Diagnostics.MarkEvaluationFailure then
            Middleware.Diagnostics.MarkEvaluationFailure("LUA_COMPILE_ERROR")
        end
        return false, required_compile_error, "LUA_COMPILE_ERROR"
    end

    if not success then
        if Middleware.Diagnostics.MarkEvaluationFailure then
            Middleware.Diagnostics.MarkEvaluationFailure("LUA_RUNTIME_ERROR")
        end
        return false, string.format("Runtime Error: %s", tostring(exec_err)), "LUA_RUNTIME_ERROR"
    end

    return true, ret_vals
end

---🟨 Shared
---Output layer for agent-tools console output. Command handlers emit through
---this (never raw Console.Log) so tests can patch it and capture the exact
---text before it reaches the console.
---@param ... any string.format arguments (first arg = format string)
function Middleware.Diagnostics.Log(...)
    Console.Log(...)
end

---🟨 Shared
---Error output layer (same capture point as Middleware.Diagnostics.Log).
---@param ... any string.format arguments (first arg = format string)
function Middleware.Diagnostics.Error(...)
    Console.Error(...)
end

---🟨 Shared
---Warning output layer (same capture point as Middleware.Diagnostics.Log).
---@param ... any string.format arguments (first arg = format string)
function Middleware.Diagnostics.Warn(...)
    Console.Warn(...)
end
