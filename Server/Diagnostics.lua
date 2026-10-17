---Evaluates a Lua string snippet safely and returns success, return values, or traceback.
---Delegates to the shared Middleware.Diagnostics.EvalSnippet core (chunk name "lua_run" so
---error text is unchanged); multi-value returns are stripped of table.pack's
---`n` field so lua_run's dump output stays byte-identical.
---@param code_str string Lua code string to execute
---@return boolean success
---@return any result_or_err
local function EvalLuaSnippet(code_str)
    local report = Middleware.Diagnostics.GetCommandReport()
    local success, result = Middleware.Diagnostics.EvalSnippet(code_str, "lua_run", nil, report and report.Package)
    if not success then
        return false, result
    end
    local ret_vals = result
    if ret_vals.n == 1 then
        return true, ret_vals[1]
    elseif ret_vals.n > 1 then
        local values = {}
        for i = 1, ret_vals.n do
            values[i] = ret_vals[i]
        end
        return true, values
    end
    return true, "OK (No return value)"
end

---🟦 Server
---lua_run command body (extracted for testability). Emits via the output
---layer so tests can capture the text before it reaches the console.
---@param ... any Raw command arguments (code string pieces)
function Middleware.Diagnostics.HandleLuaRun(...)
    local code = table.concat({ ... }, " ")
    if code == "" then
        Middleware.Diagnostics.Log("[lua_run] Usage: lua_run <lua_code>")
        return
    end

    Middleware.Diagnostics.Log("[lua_run] Executing: %s", code)
    local success, result = EvalLuaSnippet(code)
    if success then
        if type(result) == "table" then
            Middleware.Diagnostics.Log("[lua_run] Result:\n%s", NanosTable.Dump(result))
        else
            Middleware.Diagnostics.Log("[lua_run] Result: %s", tostring(result))
        end
    else
        Middleware.Diagnostics.Error("[lua_run] Failed: %s", tostring(result))
    end
end

-- Register 'lua_run' server console command
Middleware.Diagnostics.RegisterCommand("lua_run", Middleware.Diagnostics.HandleLuaRun, "Executes server Lua code dynamically", { "code" })

---🟦 Server
---client_lua_run command body (extracted for testability). Targets a specific
---player ID via the pairs()-based lookup (task 001) or broadcasts; the
---not-found branch lists the connected players (task 002).
---@param ... any Raw command arguments (target_or_code, code)
function Middleware.Diagnostics.HandleClientLuaRun(...)
    local args = { ... }
    if #args == 0 then
        Middleware.Diagnostics.Error("[client_lua_run] Usage: client_lua_run [player_id|all] <lua_code>")
        return
    end

    local target_id = tonumber(args[1])
    local code = ""
    local target_player = nil

    if args[1] == "all" then
        code = table.concat(args, " ", 2)
    elseif target_id ~= nil then
        -- Specific player target
        code = table.concat(args, " ", 2)
        target_player = Middleware.Diagnostics.FindPlayerById(Player.GetPairs(), target_id)
        if not target_player then
            Middleware.Diagnostics.Error("[client_lua_run] Player ID %d not found. Connected players: %s.",
                target_id, Middleware.Diagnostics.FormatPlayerList(Player.GetPairs()))
            return
        end
    else
        -- Broadcast to all players
        code = table.concat(args, " ")
    end

    if code == "" then
        Middleware.Diagnostics.Error("[client_lua_run] Usage: client_lua_run [player_id|all] <lua_code>")
        return
    end

    Middleware.Diagnostics.DispatchClientLua(code, target_player)

end

-- Register 'client_lua_run' server console command
Middleware.Diagnostics.RegisterCommand("client_lua_run", Middleware.Diagnostics.HandleClientLuaRun, "Executes Lua code on client(s) via remote events", { "target_or_code", "code" })

---🟦 Server
---dump_table command body (extracted for testability).
---@param ... any Raw command arguments (expression pieces)
function Middleware.Diagnostics.HandleDumpTable(...)
    local code = table.concat({ ... }, " ")
    if code == "" then
        Middleware.Diagnostics.Log("[dump_table] Usage: dump_table <lua_expression>")
        return
    end

    local eval_str = string.format("return %s", code)
    local success, result = EvalLuaSnippet(eval_str)
    if success then
        if type(result) == "table" then
            Middleware.Diagnostics.Log("[dump_table] NanosTable.Dump:\n%s", NanosTable.Dump(result))
        else
            Middleware.Diagnostics.Log("[dump_table] Result: %s (type: %s)", tostring(result), type(result))
        end
    else
        Middleware.Diagnostics.Error("[dump_table] Error evaluating expression: %s", tostring(result))
    end
end

-- Register 'dump_table' server console command
Middleware.Diagnostics.RegisterCommand("dump_table", Middleware.Diagnostics.HandleDumpTable, "Dumps a Lua expression using NanosTable.Dump", { "expression" })

---🟦 Server
---dump_special command body (extracted for testability).
---@param ... any Raw command arguments (expression pieces)
function Middleware.Diagnostics.HandleDumpSpecial(...)
    local code = table.concat({ ... }, " ")
    if code == "" then
        Middleware.Diagnostics.Log("[dump_special] Usage: dump_special <lua_expression>")
        return
    end

    local eval_str = string.format("return %s", code)
    local success, result = EvalLuaSnippet(eval_str)
    if success then
        Middleware.Diagnostics.Log("[dump_special] FormatDumpSpecial:\n%s", Middleware.Diagnostics.FormatDumpSpecial(result))
    else
        Middleware.Diagnostics.Error("[dump_special] Error evaluating expression: %s", tostring(result))
    end
end

-- Register 'dump_special' server console command
Middleware.Diagnostics.RegisterCommand("dump_special", Middleware.Diagnostics.HandleDumpSpecial, "Dumps a table or metatable object using DumpTableSpecial", { "expression" })

---🟦 Server
---list_players command body (extracted for testability). Emits via the
---Middleware.Diagnostics.Log output layer. players is injectable for tests.
---@param players table|nil Entities table; defaults to Player.GetPairs()
function Middleware.Diagnostics.HandleListPlayers(players)
    players = players or Player.GetPairs()
    Middleware.Diagnostics.Log("=== Connected Players (%d) ===", #players)
    for _, p in pairs(players) do
        local char = p:GetControlledCharacter()
        local loc_str = "None"
        if char and char:IsValid() then
            local loc = char:GetLocation()
            loc_str = string.format("X=%.1f Y=%.1f Z=%.1f", loc.X, loc.Y, loc.Z)
        end
        Middleware.Diagnostics.Log("  - ID: %d | Name: %s | Ping: %d ms | Char Loc: %s",
            p:GetID(), p:GetName(), p:GetPing(), loc_str)
    end
end

-- Register 'list_players' server console command
Middleware.Diagnostics.RegisterCommand("list_players", Middleware.Diagnostics.HandleListPlayers, "Lists all connected players and status")

---🟦 Server
---list_entities command body (extracted for testability). Uses # on GetPairs()
---results (the length operator works on the iterator proxy, task 001).
function Middleware.Diagnostics.HandleListEntities()
    local classes = {
        Character = Character.GetPairs(),
        Vehicle = Vehicle.GetPairs(),
        Prop = Prop.GetPairs(),
        Trigger = Trigger.GetPairs(),
        WebUI = _ENV.WebUI and _ENV.WebUI.GetPairs and _ENV.WebUI.GetPairs() or {},
        Light = Light.GetPairs(),
        TextRender = TextRender.GetPairs(),
        Player = Player.GetPairs()
    }
    Middleware.Diagnostics.Log("=== World Entity Breakdown ===")
    local total = 0
    for class_name, items in pairs(classes) do
        local count = #items
        total = total + count
        Middleware.Diagnostics.Log("  - %s: %d", class_name, count)
    end
    Middleware.Diagnostics.Log("Total Entities: %d", total)
end

-- Register 'list_entities' server console command
Middleware.Diagnostics.RegisterCommand("list_entities", Middleware.Diagnostics.HandleListEntities, "Lists count of spawned entities by class")

---🟦 Server
---server_stats command body (extracted for testability).
function Middleware.Diagnostics.HandleServerStats()
    local uptime = math.floor(Server.GetTime() / 1000)
    local players_count = #Player.GetPairs()
    local characters_count = #Character.GetPairs()
    local props_count = #Prop.GetPairs()
    Middleware.Diagnostics.Log("=== Server Stats ===")
    Middleware.Diagnostics.Log("  - Uptime: %d seconds", uptime)
    Middleware.Diagnostics.Log("  - Players Connected: %d", players_count)
    Middleware.Diagnostics.Log("  - Characters Active: %d", characters_count)
    Middleware.Diagnostics.Log("  - Props Spawned: %d", props_count)
end

-- Register 'server_stats' server console command
Middleware.Diagnostics.RegisterCommand("server_stats", Middleware.Diagnostics.HandleServerStats, "Prints server performance and population stats")

---@class MiddlewareDiagnosticPackageDescriptor
---@field name string Package folder / identifier
---@field title? string Display title
---@field type? integer PackageType enum numeric value
---@field version? string Version string
---@field author? string Author string

---@class MiddlewareDiagnosticFormatPackageOptions
---@field is_all_mode? boolean Whether installed packages are being displayed
---@field loaded_by_name? table<string, boolean> Map of package name to loaded status

---@class MiddlewareDiagnosticPackageProviders
---@field get_packages? fun(only_loaded: boolean): table[]
---@field is_package_loaded? fun(name: string): boolean

local package_type_names = {}

---🟦 Server
---Initializes the reverse mapping of PackageType enum values to names.
---Warns if the PackageType enum table is missing or contains no valid positive types.
---@param enum_table? table Optional PackageType enum table override (defaults to global PackageType)
---@return integer count Number of valid package types registered
function Middleware.Diagnostics.InitPackageTypeNames(enum_table)
    local target = enum_table or PackageType
    local count = 0

    package_type_names = {}

    if type(target) == "table" then
        for name, value in pairs(target) do
            if type(value) == "number" and value > 0 then
                package_type_names[value] = name
                count = count + 1
            end
        end
    end

    if count == 0 then
        Middleware.Diagnostics.Warn("[middleware] PackageType enum was not found or contains no valid types on startup.")
    end

    return count
end

Middleware.Diagnostics.InitPackageTypeNames()

---🟦 Server
---Formats a list of package descriptor tables into deterministic log output lines.
---@param packages MiddlewareDiagnosticPackageDescriptor[] List of package descriptors
---@param options? MiddlewareDiagnosticFormatPackageOptions Formatting options
---@return string[] lines Formatted log lines
function Middleware.Diagnostics.FormatPackageList(packages, options)
    options = options or {}
    local is_all_mode = options.is_all_mode == true
    local loaded_by_name = options.loaded_by_name or {}

    local list = {}
    if packages then
        for _, pkg in ipairs(packages) do
            table.insert(list, pkg)
        end
    end

    table.sort(list, function(a, b)
        return (a.name or "") < (b.name or "")
    end)

    local lines = {}
    local count = #list
    local header = is_all_mode and string.format("=== Installed Packages (%d) ===", count)
        or string.format("=== Loaded Packages (%d) ===", count)
    table.insert(lines, header)

    if count == 0 then
        table.insert(lines, "  (No packages found)")
        return lines
    end

    for _, pkg in ipairs(list) do
        local type_name = "Unknown (" .. tostring(pkg.type) .. ")"
        if pkg.type and package_type_names[pkg.type] then
            type_name = package_type_names[pkg.type]
        end

        local name = pkg.name or "Unknown"
        local version = (pkg.version and pkg.version ~= "") and pkg.version or "Unknown"
        local author = (pkg.author and pkg.author ~= "") and pkg.author or "Unknown"
        local title = (pkg.title and pkg.title ~= "") and pkg.title or "Unknown"

        local status_prefix = ""
        if is_all_mode then
            local is_loaded = loaded_by_name[name] == true
            status_prefix = is_loaded and "[Loaded] " or "[Unloaded] "
        end

        local item_line
        if title == name then
            item_line = string.format("  - %s[%s] %s (v%s) by %s", status_prefix, type_name, name, version, author)
        else
            item_line = string.format("  - %s[%s] %s (v%s) by %s - %s", status_prefix, type_name, name, version, author, title)
        end
        table.insert(lines, item_line)
    end

    return lines
end

---🟦 Server
---list_packages console command handler.
---@param mode? string Optional mode: "loaded", "all", or "--all"
---@param packages_override? any Injected package descriptors for tests (or extra argument from console)
---@param providers? MiddlewareDiagnosticPackageProviders Injected query providers for tests
---@param ... any Extra console arguments
function Middleware.Diagnostics.HandleListPackages(mode, packages_override, providers, ...)
    if select("#", ...) > 0 or (packages_override ~= nil and type(packages_override) ~= "table") then
        Middleware.Diagnostics.Error("Usage: list_packages [loaded|all|--all]")
        return
    end

    local only_loaded = true
    if mode == nil or mode == "" or mode == "loaded" then
        only_loaded = true
    elseif mode == "all" or mode == "--all" then
        only_loaded = false
    else
        Middleware.Diagnostics.Error("Usage: list_packages [loaded|all|--all]")
        return
    end

    local packages = packages_override
    if packages == nil then
        if providers and providers.get_packages then
            packages = providers.get_packages(only_loaded)
        else
            packages = Server.GetPackages(only_loaded)
        end
    end

    local is_all_mode = not only_loaded
    local loaded_by_name = {}
    if is_all_mode and packages then
        local status_fn = (providers and providers.is_package_loaded) or Server.IsPackageLoaded
        for _, pkg in ipairs(packages) do
            if pkg.name then
                loaded_by_name[pkg.name] = status_fn(pkg.name) == true
            end
        end
    end

    local lines = Middleware.Diagnostics.FormatPackageList(packages, {
        is_all_mode = is_all_mode,
        loaded_by_name = loaded_by_name,
    })

    for _, line in ipairs(lines) do
        Middleware.Diagnostics.Log("%s", line)
    end
end

-- Register 'list_packages' server console command
Middleware.Diagnostics.RegisterCommand(
    "list_packages",
    Middleware.Diagnostics.HandleListPackages,
    "Lists loaded (or all installed) packages and metadata",
    { "mode?" }
)

-- Client errors forwarded by the agent-tools client package
-- (narrow error surface; full log capture is clogs-bridge's role). Validated
-- and throttled per player so a malicious client cannot flood the console.
-- Server-side per-player throttle shared by the structured and legacy routes.
local client_error_throttle = {}

---🟦 Server
---Consumes a player's shared client-error cooldown after payload validation.
---@param player Player
---@param now_ms number
---@return boolean allowed
local function ConsumeClientErrorThrottle(player, now_ms)
    local config = Middleware.Diagnostics.GetErrorConfig()
    local player_id = player:GetID()
    local last = client_error_throttle[player_id]
    if last and (now_ms - last) < config.cooldown_ms then
        return false
    end
    client_error_throttle[player_id] = now_ms
    return true
end

---🟦 Server
---Returns the throttle record for a player ID (for testing).
---@param player_id integer
---@return integer|nil
function Middleware.Diagnostics.GetClientErrorThrottle(player_id)
    return client_error_throttle[player_id]
end

---🟦 Server
---Clears the server-side per-player throttle map (for testing).
function Middleware.Diagnostics.ClearClientErrorThrottle()
    client_error_throttle = {}
end

---🟦 Server
---Handles structured client error envelopes from the Middleware:ClientError remote route.
---Validates player authority, schema bounds, and per-player throttling.
---@param player Player
---@param envelope table
function Middleware.Diagnostics.HandleClientError(player, envelope)
    if not player or not player:IsValid() then
        return
    end

    local ok, clean_envelope = Middleware.Diagnostics.ValidateClientErrorEnvelope(envelope)
    if not ok or not clean_envelope then
        return
    end

    local now_ms = Server.GetTime()
    local pid = player:GetID()
    if not ConsumeClientErrorThrottle(player, now_ms) then return end

    local identity = string.format("%s (ID: %d)", player:GetName(), pid)
    for _, entry in ipairs(clean_envelope.entries) do
        local formatted = Middleware.Diagnostics.FormatClientError(identity, entry, clean_envelope.sent_at_ms, now_ms)
        if entry.expected then
            Middleware.Diagnostics.Log("%s", formatted)
        else
            Middleware.Diagnostics.Error("%s", formatted)
        end
    end
end

---🟦 Server
---Handles bounded legacy string messages from old AgentTools and Middleware clients.
---The player identity is server-derived and this path shares the structured route's throttle.
---@param player Player
---@param message any
function Middleware.Diagnostics.HandleLegacyClientError(player, message)
    if not player or not player:IsValid() then
        return
    end
    if not Middleware.Diagnostics.ValidateLegacyClientErrorMessage(message) then
        return
    end
    local now_ms = Server.GetTime()
    if not ConsumeClientErrorThrottle(player, now_ms) then return end
    local identity = string.format("%s (ID: %d)", player:GetName(), player:GetID())
    Middleware.Diagnostics.Error("%s", Middleware.Diagnostics.FormatLegacyClientError(identity, message, now_ms))
end

---🟦 Server
---Deprecated Middleware handler retained for existing string producers.
---@param player Player
---@param message any
function Middleware.Diagnostics.HandleClientLoadError(player, message)
    Middleware.Diagnostics.HandleLegacyClientError(player, message)
end

---🟦 Server
---Registers the structured diagnostic route and bounded legacy compatibility routes.
---@param subscribe_remote function Remote event subscription function
function Middleware.Diagnostics.SubscribeClientErrorRoutes(subscribe_remote)
    subscribe_remote("Middleware:ClientError", Middleware.Diagnostics.HandleClientError)
    subscribe_remote("Middleware:ClientLoadError", Middleware.Diagnostics.HandleLegacyClientError)
    subscribe_remote("AgentTools:ClientLoadError", Middleware.Diagnostics.HandleLegacyClientError)
end

Middleware.Diagnostics.SubscribeClientErrorRoutes(Events.SubscribeRemote)

Player.Subscribe("Destroy", function(player)
    if player and player:IsValid() then
        client_error_throttle[player:GetID()] = nil
    end
end)

-- Release the per-player throttle state on package unload/reload so stale
-- entries never accumulate across reloads.
Package.Subscribe("Unload", function()
    client_error_throttle = {}
end)

Package.Require("Server/Commands.lua")
