-- Client-side runtime error forwarding. Engine logs use neutral attribution;
-- explicitly owned commands and expected probes carry their own snapshots.
-- Subscribed at the TOP of this file to maximize the capture window (errors
-- from packages loaded before middleware on a fresh join may be missed).

---🟧 Client
---Pending structured error entries not yet flushed (deferred until a player exists).
local error_buffer = {}
---Monotonic ms of the last flush (nil = never flushed).
local error_last_flush_ms = nil
---Whether the LogEntry subscription is active (idempotence across reloads).
local error_subscribed = false
---Id of the cooldown flush timer, nil when none is scheduled.
local error_flush_timer = nil
local FlushErrorBuffer

---🟧 Client
---Schedules one retry after the remaining server-forwarding cooldown.
---@param minimum_delay_ms integer|nil
local function ScheduleErrorFlush(minimum_delay_ms)
    if error_flush_timer or #error_buffer == 0 or not Client.GetLocalPlayer() then
        return
    end
    local config = Middleware.Diagnostics.GetErrorConfig()
    local now_ms = Client.GetTime()
    local delay_ms = minimum_delay_ms or 0
    if error_last_flush_ms then
        delay_ms = math.max(delay_ms, config.cooldown_ms - (now_ms - error_last_flush_ms))
    end
    delay_ms = math.max(0, delay_ms)
    error_flush_timer = Timer.SetTimeout(function()
        error_flush_timer = nil
        FlushErrorBuffer()
        if #error_buffer > 0 then
            ScheduleErrorFlush(config.cooldown_ms)
        end
    end, delay_ms)
end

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
    if error_flush_timer then
        Timer.ClearTimeout(error_flush_timer)
        error_flush_timer = nil
    end
    error_last_flush_ms = nil
end

---🟧 Client
---Flushes buffered error messages to the server (rate-bounded).
---@return boolean sent Whether an envelope was sent
FlushErrorBuffer = function()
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
    local envelope = {
        version = 1,
        sent_at_ms = math.floor(now_ms),
        entries = Middleware.Diagnostics.BuildClientErrorBatch(error_buffer, count, config.max_len),
    }
    local valid = Middleware.Diagnostics.ValidateClientErrorEnvelope(envelope)
    if not valid then
        return false
    end

    local sent = pcall(Events.CallRemote, "Middleware:ClientError", Reliability.Reliable, envelope)
    if not sent then
        ScheduleErrorFlush(config.cooldown_ms)
        return false
    end

    for _ = 1, count do
        table.remove(error_buffer, 1)
    end
    error_last_flush_ms = now_ms

    -- If more entries remain, schedule cooldown drainage timer
    if #error_buffer > 0 then
        ScheduleErrorFlush()
    end

    return true
end
Middleware.Diagnostics.FlushErrorBuffer = FlushErrorBuffer

---🟧 Client
---Queues and immediately attempts to send a diagnostic with explicit ownership.
---@param text string
---@param log_type LogType
---@param origin string
---@param context table|nil
---@return boolean queued
function Middleware.Diagnostics.ReportClientError(text, log_type, origin, context)
    local entry = Middleware.Diagnostics.CreateClientErrorEntry(text, log_type, origin, context)
    Middleware.Diagnostics.QueueClientErrorEntry(entry)
    FlushErrorBuffer()
    if #error_buffer > 0 then
        ScheduleErrorFlush()
    end
    return true
end

---🟧 Client
---Queues an explicitly owned expected report from the active expected scope.
---@param text string
---@param log_type LogType
---@return boolean queued
function Middleware.Diagnostics.ReportExpectedClientError(text, log_type)
    local entry = Middleware.Diagnostics.CreateExpectedClientErrorEntry(text, log_type)
    if not entry then
        return false
    end
    Middleware.Diagnostics.QueueClientErrorEntry(entry)
    FlushErrorBuffer()
    if #error_buffer > 0 then
        ScheduleErrorFlush()
    end
    return true
end

---🟧 Client
---LogEntry handler: filters error-level entries and queues them.
---@param text string Log message
---@param log_type LogType Engine log type
---@return ClientErrorEntry|nil entry
function Middleware.Diagnostics.CreateClientRuntimeErrorEntry(text, log_type)
    if not Middleware.Diagnostics.ShouldForwardLogType(log_type) then
        return nil
    end
    return Middleware.Diagnostics.CreateClientErrorEntry(text, log_type)
end

---🟧 Client
---@param text string Log message
---@param log_type LogType Engine log type
function Middleware.Diagnostics.HandleClientLogEntry(text, log_type)
    local entry = Middleware.Diagnostics.CreateClientRuntimeErrorEntry(text, log_type)
    if not entry then
        return
    end
    -- The engine callback has no reliable request/scope ownership token.
    Middleware.Diagnostics.QueueClientErrorEntry(entry)
    FlushErrorBuffer()

    if #error_buffer > 0 then
        ScheduleErrorFlush()
    end
end

local HandleClientLogEntry = Middleware.Diagnostics.HandleClientLogEntry

if not error_subscribed then
    error_subscribed = true
    Console.Subscribe("LogEntry", HandleClientLogEntry)
end

-- Flush immediately once the local player is spawned (readiness for fresh joins)
Player.Subscribe("SpawnLocalPlayer", function()
    FlushErrorBuffer()
    if #error_buffer > 0 then
        ScheduleErrorFlush()
    end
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
    Middleware.Diagnostics.ClearExpectedErrorScopes()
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
        Middleware.Diagnostics.ReportClientError(result, LogType.ScriptingError, "command", {
            command = "client_lua_run",
        })
        Middleware.Diagnostics.Log("[client_lua_run] Error:\n%s", result)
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
        Middleware.Diagnostics.ReportClientError(result, LogType.ScriptingError, "command", {
            command = "client_dump_special",
        })
        Middleware.Diagnostics.Log("[client_dump_special] Error:\n%s", result)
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
