-- Client-side load/reload error surfacing: error-level engine LogEntrys are
-- buffered and forwarded to the server in rate-bounded batches, so a client
-- that silently fails to load a package is detected on the server console.
-- Subscribed at the TOP of this file to maximize the capture window (errors
-- from packages loaded before agent-tools on a fresh join may be missed).

---🟧 Client
---Pending structured error entries not yet flushed (deferred until a player exists).
local error_buffer = {}
---Monotonic ms of the last flush (nil = never flushed).
local error_last_flush_ms = nil
---Whether the LogEntry subscription is active (idempotence across reloads).
local error_subscribed = false
---Id of the cooldown flush timer, nil when none is scheduled.
local error_flush_timer = nil

---🟧 Client
---Queues a structured error entry, capping the buffer at max_queue (drops oldest on overflow).
---@param entry table
function Middleware.Diagnostics.QueueClientErrorEntry(entry)
    local config = Middleware.Diagnostics.GetErrorConfig()
    table.insert(error_buffer, entry)
    while #error_buffer > config.max_queue do
        table.remove(error_buffer, 1)
    end
end

---🟧 Client
---Returns a copy of the current pending client error buffer (for testing/inspection).
---@return table
function Middleware.Diagnostics.GetClientErrorBuffer()
    local copy = {}
    for i, v in ipairs(error_buffer) do
        copy[i] = v
    end
    return copy
end

---🟧 Client
---Clears the client error buffer (for testing).
function Middleware.Diagnostics.ClearClientErrorBuffer()
    error_buffer = {}
end

---🟧 Client
---Flushes buffered error messages to the server (rate-bounded).
---@return boolean sent Whether an envelope was sent
function Middleware.Diagnostics.FlushErrorBuffer()
    local now_ms = Client.GetTime()
    if not Middleware.Diagnostics.ShouldForwardErrorNow(error_last_flush_ms, now_ms) then
        return false
    end
    if #error_buffer == 0 then
        return false
    end
    -- If local player is not yet spawned, defer send; keep structured entries intact in queue
    if not Client.GetLocalPlayer() then
        return false
    end

    local config = Middleware.Diagnostics.GetErrorConfig()
    local count = math.min(#error_buffer, config.max_batch)
    local to_send = {}
    local remaining_budget = config.max_len

    for i = 1, count do
        local orig = error_buffer[i]
        local entry = {
            text = orig.text,
            severity = orig.severity,
            captured_at_ms = orig.captured_at_ms,
            sequence = orig.sequence,
            origin = orig.origin,
            expected = orig.expected,
            truncated = orig.truncated,
            scope_id = orig.scope_id,
            command = orig.command,
            execution_id = orig.execution_id,
            package_name = orig.package_name,
        }

        local text_len = #entry.text
        if text_len > remaining_budget then
            entry.text = entry.text:sub(1, math.max(0, remaining_budget))
            entry.truncated = true
            remaining_budget = 0
        else
            remaining_budget = remaining_budget - text_len
        end
        table.insert(to_send, entry)
    end

    -- Remove sent batch from buffer
    for _ = 1, count do
        table.remove(error_buffer, 1)
    end

    error_last_flush_ms = now_ms

    local envelope = {
        version = 1,
        sent_at_ms = math.floor(now_ms),
        entries = to_send,
    }

    Events.CallRemote("Middleware:ClientError", Reliability.Reliable, envelope)

    -- If more entries remain, schedule cooldown drainage timer
    if #error_buffer > 0 and not error_flush_timer then
        error_flush_timer = Timer.SetTimeout(function()
            error_flush_timer = nil
            Middleware.Diagnostics.FlushErrorBuffer()
        end, config.cooldown_ms)
    end

    return true
end

local FlushErrorBuffer = Middleware.Diagnostics.FlushErrorBuffer

---🟧 Client
---LogEntry handler: filters error-level entries and queues them.
---@param text string Log message
---@param log_type LogType Engine log type
local function HandleClientLogEntry(text, log_type)
    if not Middleware.Diagnostics.ShouldForwardLogType(log_type) then
        return
    end
    local entry = Middleware.Diagnostics.CreateClientErrorEntry(text, log_type)
    Middleware.Diagnostics.QueueClientErrorEntry(entry)
    FlushErrorBuffer()

    local config = Middleware.Diagnostics.GetErrorConfig()
    if not error_flush_timer and #error_buffer > 0 then
        error_flush_timer = Timer.SetTimeout(function()
            error_flush_timer = nil
            FlushErrorBuffer()
        end, config.cooldown_ms)
    end
end

if not error_subscribed then
    error_subscribed = true
    Console.Subscribe("LogEntry", HandleClientLogEntry)
end

-- Flush immediately once the local player is spawned (readiness for fresh joins)
Player.Subscribe("SpawnLocalPlayer", function()
    FlushErrorBuffer()
end)

Package.Subscribe("Unload", function()
    if error_flush_timer then
        Timer.ClearTimeout(error_flush_timer)
        error_flush_timer = nil
    end
    if error_subscribed then
        Console.Unsubscribe("LogEntry", HandleClientLogEntry)
        error_subscribed = false
    end
    error_buffer = {}
    error_last_flush_ms = nil
end)

---Evaluates client-side Lua string safely.
---Delegates to the shared Middleware.Diagnostics.EvalSnippet core (chunk name "client_lua"
---so error text is unchanged) and formats via FormatReturnValues (task 002).
---@param code_str string Lua code string to execute
---@return boolean success
---@return string result_or_err
local function EvalClientSnippet(code_str)
    local success, result = Middleware.Diagnostics.EvalSnippet(code_str, "client_lua")
    if not success then
        return false, tostring(result)
    end
    ---@cast result table
    return true, Middleware.Diagnostics.FormatReturnValues(result)
end

---🟧 Client
---client_lua_run command body (extracted for testability). Emits via the
---output layer so tests can capture the text before it reaches the console.
---@param ... any Raw command arguments (code string pieces)
function Middleware.Diagnostics.HandleClientLuaRun(...)
    local code = table.concat({ ... }, " ")
    if code == "" then
        Middleware.Diagnostics.Log("[client_lua_run] Usage: client_lua_run <lua_code>")
        return
    end

    Middleware.Diagnostics.Log("[client_lua_run] Executing local client code: %s", code)
    local success, result = EvalClientSnippet(code)

    if success then
        Middleware.Diagnostics.Log("[client_lua_run] Result:\n%s", result)
    else
        Middleware.Diagnostics.Error("[client_lua_run] Error:\n%s", result)
    end
end

-- Register client console command 'client_lua_run'
Middleware.Diagnostics.RegisterCommand("client_lua_run", Middleware.Diagnostics.HandleClientLuaRun, "Executes local client Lua code dynamically", { "code" })

---🟧 Client
---client_dump_special command body (extracted for testability).
---@param ... any Raw command arguments (expression pieces)
function Middleware.Diagnostics.HandleClientDumpSpecial(...)
    local code = table.concat({ ... }, " ")
    if code == "" then
        Middleware.Diagnostics.Log("[client_dump_special] Usage: client_dump_special <lua_expression>")
        return
    end

    local eval_str = string.format("return %s", code)
    local success, result = EvalClientSnippet(eval_str)

    if success then
        Middleware.Diagnostics.Log("[client_dump_special] FormatDumpSpecial:\n%s", result)
    else
        Middleware.Diagnostics.Error("[client_dump_special] Error:\n%s", result)
    end
end

-- Register client console command 'client_dump_special'
Middleware.Diagnostics.RegisterCommand("client_dump_special", Middleware.Diagnostics.HandleClientDumpSpecial, "Dumps a local client table or metatable object using DumpTableSpecial", { "expression" })

---🟧 Client
---client_stats command body (extracted for testability).
function Middleware.Diagnostics.HandleClientStats()
    local char = Client.GetLocalPlayer() and Client.GetLocalPlayer():GetControlledCharacter()
    local pos_str = "None"
    if char and char:IsValid() then
        local loc = char:GetLocation()
        pos_str = string.format("X=%.1f Y=%.1f Z=%.1f", loc.X, loc.Y, loc.Z)
    end
    Middleware.Diagnostics.Log("=== Client Stats ===")
    Middleware.Diagnostics.Log("  - Character Location: %s", pos_str)
    Middleware.Diagnostics.Log("  - Active WebUI Instances: %d", #WebUI.GetPairs())
end

-- Register client console command 'client_stats'
Middleware.Diagnostics.RegisterCommand("client_stats", Middleware.Diagnostics.HandleClientStats, "Displays local client state and stats")

Package.Require("Client/Commands.lua")
