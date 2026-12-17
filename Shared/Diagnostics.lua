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

local ERROR_CONTEXT_FIELDS = {
    execution_id = true,
    command = true,
    scope_id = true,
    package_name = true,
}

local ERROR_ORIGINS = {
    runtime = true,
    load = true,
    reload = true,
    command = true,
    test = true,
    probe = true,
}

---Returns true only for a known origin string.
---@param origin any
---@return boolean
local function IsClientErrorOrigin(origin)
    return type(origin) == "string" and ERROR_ORIGINS[origin] == true
end

---🟨 Shared
---Copies supported short context fields from a diagnostic ownership snapshot.
---@param context table|nil
---@return table copy
local function CopyClientErrorContext(context)
    local copy = {}
    if type(context) ~= "table" then
        return copy
    end
    for key in next, context do
        if key ~= "origin" and not ERROR_CONTEXT_FIELDS[key] then
            return {}
        end
    end
    for key in pairs(ERROR_CONTEXT_FIELDS) do
        local value = rawget(context, key)
        if type(value) == "string" and value ~= "" and #value <= ERROR_MAX_CONTEXT_LEN then
            copy[key] = value
        end
    end
    return copy
end

---🟨 Shared
---Executes a callback inside an explicit expected-error ownership scope.
---Native LogEntry callbacks remain unowned; use CreateExpectedClientErrorEntry
---for a report explicitly produced by this callback.
---Restores parent scope on completion or error.
---@param context table|nil Context fields (scope_id, command, execution_id, package_name)
---@param callback function
---@param ... any Arguments passed to callback
---@return any ... Callback return values
function Middleware.Diagnostics.WithExpectedError(context, callback, ...)
    if type(callback) ~= "function" then
        error("WithExpectedError requires a callback", 2)
    end
    local scope = CopyClientErrorContext(context)
    local origin = type(context) == "table" and rawget(context, "origin") or nil
    scope.origin = IsClientErrorOrigin(origin) and origin or "test"
    table.insert(expected_scope_stack, scope)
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

---🟨 Shared
---Clears expected-error scopes during package teardown.
function Middleware.Diagnostics.ClearExpectedErrorScopes()
    expected_scope_stack = {}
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
---Creates an ordinary ClientErrorEntry snapshot. Active expected scopes do not
---affect native or otherwise unowned records.
---@param text string
---@param log_type LogType
---@param origin string|nil Optional known origin (defaults to "runtime")
---@param context table|nil Explicit context owned by the caller
---@return ClientErrorEntry entry
function Middleware.Diagnostics.CreateClientErrorEntry(text, log_type, origin, context)
    client_error_sequence = client_error_sequence + 1
    local now_ms = (Client and Client.GetTime) and Client.GetTime() or ((Server and Server.GetTime) and Server.GetTime() or 0)
    local resolved_origin = IsClientErrorOrigin(origin) and origin or "runtime"

    local entry = {
        text = tostring(text),
        severity = Middleware.Diagnostics.GetCanonicalSeverity(log_type),
        captured_at_ms = math.floor(now_ms),
        sequence = client_error_sequence,
        origin = resolved_origin,
        expected = false,
        truncated = false,
    }

    for key, value in pairs(CopyClientErrorContext(context)) do
        entry[key] = value
    end

    return entry
end

---🟨 Shared
---Creates a report explicitly owned by the active expected-error callback.
---@param text string
---@param log_type LogType
---@return ClientErrorEntry|nil entry
function Middleware.Diagnostics.CreateExpectedClientErrorEntry(text, log_type)
    local scope = Middleware.Diagnostics.GetActiveExpectedScope()
    if not scope then
        return nil
    end
    local entry = Middleware.Diagnostics.CreateClientErrorEntry(text, log_type, scope.origin or "test", scope)
    entry.expected = true
    return entry
end

---Returns true when a client timestamp or sequence is a finite exact integer.
---@param value any
---@return boolean
local function IsSafeClientErrorInteger(value)
    return type(value) == "number" and value == value and value >= 0
        and value <= 9007199254740991 and value == math.floor(value)
end

---Rejects metatable-backed/non-dense arrays and returns their exact length.
---@param value table
---@param max_entries integer
---@return integer|nil length
local function GetDenseClientErrorArrayLength(value, max_entries)
    local count = 0
    for key in next, value do
        if not IsSafeClientErrorInteger(key) or key < 1 or key > max_entries then
            return nil
        end
        count = count + 1
    end
    if count == 0 or count > max_entries then
        return nil
    end
    for index = 1, count do
        if rawget(value, index) == nil then
            return nil
        end
    end
    return count
end

---🟨 Shared
---Creates a bounded batch while distributing its aggregate text allowance
---across every selected record and retaining each record's metadata.
---@param entries table
---@param max_count integer
---@param max_len integer
---@return table batch
function Middleware.Diagnostics.BuildClientErrorBatch(entries, max_count, max_len)
    if type(entries) ~= "table" or not IsSafeClientErrorInteger(max_count)
        or not IsSafeClientErrorInteger(max_len) or max_count < 1 or max_len < 1 then
        return {}
    end
    max_count = math.min(max_count, ERROR_MAX_BATCH)
    max_len = math.min(max_len, ERROR_MAX_LEN)
    local count = math.min(#entries, max_count)
    if count == 0 then
        return {}
    end

    local per_entry = math.floor(max_len / count)
    local extra_bytes = max_len % count
    local batch = {}
    for index = 1, count do
        local original = entries[index]
        local budget = per_entry + (index <= extra_bytes and 1 or 0)
        local text = type(original.text) == "string" and original.text or tostring(original.text or "")
        local truncated = original.truncated == true
        local already_marked = text:sub(-#ERROR_TRUNCATION_MARKER) == ERROR_TRUNCATION_MARKER
        if #text > budget or (truncated and not already_marked) then
            truncated = true
            if budget <= #ERROR_TRUNCATION_MARKER then
                text = ERROR_TRUNCATION_MARKER:sub(1, budget)
            else
                local prefix_length = budget - #ERROR_TRUNCATION_MARKER
                text = text:sub(1, prefix_length) .. ERROR_TRUNCATION_MARKER
            end
        end

        local entry = {
            text = text,
            severity = original.severity,
            captured_at_ms = original.captured_at_ms,
            sequence = original.sequence,
            origin = original.origin,
            expected = original.expected == true,
            truncated = truncated,
        }
        for key in pairs(ERROR_CONTEXT_FIELDS) do
            if type(original[key]) == "string" then
                entry[key] = original[key]
            end
        end
        batch[index] = entry
    end
    return batch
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
    local allowed_keys = {
        text = true, severity = true, captured_at_ms = true, sequence = true,
        origin = true, expected = true, truncated = true,
        execution_id = true, command = true, scope_id = true, package_name = true,
    }
    for key in next, entry do
        if not allowed_keys[key] then
            return false, nil
        end
    end

    local text = rawget(entry, "text")
    local sev = rawget(entry, "severity")
    local cap_ms = rawget(entry, "captured_at_ms")
    local seq = rawget(entry, "sequence")
    local origin = rawget(entry, "origin")
    local expected = rawget(entry, "expected")
    local truncated = rawget(entry, "truncated")
    if type(text) ~= "string" or text == "" or #text > ERROR_MAX_LEN then
        return false, nil
    end
    if sev ~= "ScriptingError" and sev ~= "Error" and sev ~= "Fatal" then
        return false, nil
    end
    if not IsSafeClientErrorInteger(cap_ms) then
        return false, nil
    end
    if not IsSafeClientErrorInteger(seq) then
        return false, nil
    end
    if not IsClientErrorOrigin(origin) then
        return false, nil
    end
    if type(expected) ~= "boolean" or type(truncated) ~= "boolean" then
        return false, nil
    end

    local clean = {
        text = text,
        severity = sev,
        captured_at_ms = cap_ms,
        sequence = seq,
        origin = origin,
        expected = expected,
        truncated = truncated,
    }

    local context_count = 0
    for k in pairs(ERROR_CONTEXT_FIELDS) do
        local v = rawget(entry, k)
        if v ~= nil then
            if type(v) ~= "string" or #v > ERROR_MAX_CONTEXT_LEN then
                return false, nil
            end
            clean[k] = v
            context_count = context_count + 1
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
    for key in next, env do
        if key ~= "version" and key ~= "sent_at_ms" and key ~= "entries" then
            return false, nil
        end
    end
    if rawget(env, "version") ~= 1 then
        return false, nil
    end
    local sent_ms = rawget(env, "sent_at_ms")
    if not IsSafeClientErrorInteger(sent_ms) then
        return false, nil
    end
    local entries = rawget(env, "entries")
    if type(entries) ~= "table" then
        return false, nil
    end
    local entry_count = GetDenseClientErrorArrayLength(entries, ERROR_MAX_BATCH)
    if not entry_count then
        return false, nil
    end

    local sanitized_entries = {}
    local aggregate_text_bytes = 0
    for i = 1, entry_count do
        local ok, clean_entry = Middleware.Diagnostics.ValidateClientErrorEntry(rawget(entries, i))
        if not ok or not clean_entry then
            return false, nil
        end
        aggregate_text_bytes = aggregate_text_bytes + #clean_entry.text
        if aggregate_text_bytes > ERROR_MAX_LEN then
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
---Validates the legacy string-only client error event payload.
---@param message any
---@return boolean
function Middleware.Diagnostics.ValidateLegacyClientErrorMessage(message)
    return type(message) == "string" and message ~= "" and #message <= ERROR_MAX_LEN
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

    local context_line = "\n  [Context: unknown]"
    if #context_parts > 0 then
        context_line = "\n  [Context: " .. table.concat(context_parts, ", ") .. "]"
    end

    local body_text = entry.text
    if entry.truncated and body_text:sub(-#ERROR_TRUNCATION_MARKER) ~= ERROR_TRUNCATION_MARKER then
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
        text = text:sub(1, ERROR_MAX_LEN - #ERROR_TRUNCATION_MARKER) .. ERROR_TRUNCATION_MARKER
    end
    return Middleware.Diagnostics.FormatLegacyClientError(player_name, text, nil)
end

---🟨 Shared
---Formats a legacy string-only client error without inventing client times or context.
---@param identity string Server-derived player identity
---@param message string Legacy error text
---@param received_at_ms integer|nil Server receipt time
---@return string formatted
function Middleware.Diagnostics.FormatLegacyClientError(identity, message, received_at_ms)
    local received = received_at_ms and (tostring(received_at_ms) .. " ms (server)") or "unknown (server)"
    return string.format(
        "Client runtime error from %s:\n  [Origin: unknown, Severity: unknown, Captured: unknown (client), Sent: unknown (client), Received: %s]\n  [Context: unknown]\n%s",
        identity, received, message)
end

---🟨 Shared
---Loads and runs a Lua snippet, returning success + a table.pack'd result list
---(or the error string). Chunk name is used for error messages ("lua_run" /
---"client_lua" — keep the existing names so error text is unchanged).
---@param code_str string Lua code string to execute
---@param chunk_name string Chunk name used by load()
---@param package_api_override? table Package loader API override for deterministic tests
---@param package_name? string Loaded package execution environment
---@return boolean success
---@return table|string result_or_err Packed return values, or error message
---@return string|nil error_code Stable compile/runtime failure code
function Middleware.Diagnostics.EvalSnippet(code_str, chunk_name, package_api_override, package_name)
    if not code_str or code_str == "" then
        return false, "Empty code string"
    end

    local target_env = _ENV
    if package_name ~= nil then
        target_env = Middleware.Diagnostics.GetPackageEnvironment(package_name)
        if not target_env then
            if Middleware.Diagnostics.MarkEvaluationFailure then
                Middleware.Diagnostics.MarkEvaluationFailure("PACKAGE_NOT_LOADED")
            end
            return false, "Package is not loaded or has no valid environment export: " .. tostring(package_name), "PACKAGE_NOT_LOADED"
        end
    end
    local required_compile_error = nil
    local native_package = package_api_override or target_env.Package
    local function ResolvePath(path)
        if not package_name or type(path) ~= "string" then return path end
        local normalized = path:gsub("\\", "/"):gsub("^Packages/", ""):gsub("^%./", "")
        if normalized:sub(1, #package_name + 1) == package_name .. "/" then return normalized end
        local side = Server and "Server" or "Client"
        local candidates = { package_name .. "/" .. side .. "/" .. normalized,
            package_name .. "/Shared/" .. normalized, package_name .. "/" .. normalized, normalized }
        for _, candidate in ipairs(candidates) do
            local ok, exists = pcall(File.Exists, (Server and "Packages/" or "../") .. candidate)
            if ok and exists then return candidate end
        end
        return package_name .. "/" .. normalized
    end
    local function CheckedLoadFile(path)
        path = ResolvePath(path)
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
        if package_name then
            return function(custom_env) return compiled(custom_env or target_env) end
        end
        return compiled
    end
    local package_api = setmetatable({
        LoadFile = CheckedLoadFile,
        GetName = package_name and function() return package_name end or native_package.GetName,
        Require = function(path, ...)
            if type(path) == "string" and path:lower():match("%.lua$") then
                CheckedLoadFile(path)
            end
            return native_package.Require(ResolvePath(path), ...)
        end,
    }, { __index = function(_, key) return native_package[key] end })
    -- Keep global reads/writes in the usual environment. Only this chunk's
    -- direct Package loading calls use the checked API; imports keep their cache.
    local eval_env = setmetatable({ Package = package_api }, { __index = target_env,
        __newindex = function(env, key, value)
            if key == "Package" then rawset(env, key, value) else target_env[key] = value end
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
---@param package_name string
---@return table|nil
function Middleware.Diagnostics.GetPackageEnvironment(package_name)
    local loaded = Server and Server.IsPackageLoaded(package_name) or Client and Client.IsPackageLoaded(package_name)
    if not loaded then return nil end
    local env = rawget(_G, "_" .. package_name .. "_ENV")
    if type(env) ~= "table" then return nil end
    local package_api = rawget(env, "Package")
    if type(package_api) ~= "table" then return nil end
    local get_name = rawget(package_api, "GetName")
    local require_fn = rawget(package_api, "Require")
    if type(get_name) ~= "function" then
        local ok_get, value = pcall(function() return package_api.GetName end)
        get_name = ok_get and value or nil
    end
    if type(require_fn) ~= "function" then
        local ok_req, value = pcall(function() return package_api.Require end)
        require_fn = ok_req and value or nil
    end
    if type(get_name) ~= "function" or type(require_fn) ~= "function" then return nil end
    local ok, owner_name = pcall(get_name)
    if not ok or owner_name ~= package_name then return nil end
    return env
end

---🟨 Shared
---Output layer for middleware diagnostic console output. Command handlers emit through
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
