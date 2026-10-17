-- Server/Tests/CommandOutputTests.lua
---@diagnostic disable: duplicate-set-field
-- Captures command output through the Middleware.Diagnostics.Log/Error output layer:
-- the extracted handlers are invoked directly while the wrappers are patched,
-- then restored in ALL paths (xpcall).

local function CaptureOutput(fn)
    local lines = {}
    local original_log = Middleware.Diagnostics.Log
    local original_error = Middleware.Diagnostics.Error
    Middleware.Diagnostics.Log = function(...) table.insert(lines, string.format(...)) end
    Middleware.Diagnostics.Error = function(...) table.insert(lines, "[error] " .. string.format(...)) end
    local ok, err = xpcall(fn, debug.traceback)
    Middleware.Diagnostics.Log = original_log
    Middleware.Diagnostics.Error = original_error
    return ok, err, lines
end

local function HasLineStartingWith(lines, prefix)
    for _, line in ipairs(lines) do
        if line:sub(1, #prefix) == prefix then
            return true
        end
    end
    return false
end

local function FakePlayer(id, name)
    return {
        GetID = function() return id end,
        GetName = function() return name end,
        GetPing = function() return 12 end,
        GetControlledCharacter = function() return nil end,
    }
end

Collider.describe("Middleware.Diagnostics.HandleLuaRun", function()
    Collider.it("logs the Executing line and dumps multi-value results", function()
        local ok, _, lines = CaptureOutput(function()
            Middleware.Diagnostics.HandleLuaRun("return 1, 2, 3")
        end)
        Collider.expect(ok).to.equal(true)
        Collider.expect(HasLineStartingWith(lines, "[lua_run] Executing: return 1, 2, 3")).to.equal(true)
        local result_line = ""
        for _, line in ipairs(lines) do
            if line:sub(1, #"[lua_run] Result:") == "[lua_run] Result:" then
                result_line = line
            end
        end
        Collider.expect(result_line ~= "").to.equal(true)
        Collider.expect(result_line:find("1") ~= nil).to.equal(true)
        Collider.expect(result_line:find("2") ~= nil).to.equal(true)
        Collider.expect(result_line:find("3") ~= nil).to.equal(true)
    end)

    Collider.it("reports a syntax error line for invalid code", function()
        local ok, _, lines = CaptureOutput(function()
            Middleware.Diagnostics.HandleLuaRun("local x = =")
        end)
        Collider.expect(ok).to.equal(true)
        Collider.expect(HasLineStartingWith(lines, "[error] [lua_run] Failed: Syntax Error:")).to.equal(true)
    end)
end)

Collider.describe("Middleware.Diagnostics.HandleDumpTable", function()
    Collider.it("dumps a table expression with its keys", function()
        local ok, _, lines = CaptureOutput(function()
            Middleware.Diagnostics.HandleDumpTable("{ a = 1 }")
        end)
        Collider.expect(ok).to.equal(true)
        local dump_line = ""
        for _, line in ipairs(lines) do
            if line:sub(1, #"[dump_table] NanosTable.Dump:") == "[dump_table] NanosTable.Dump:" then
                dump_line = line
            end
        end
        Collider.expect(dump_line ~= "").to.equal(true)
        Collider.expect(dump_line:find("a") ~= nil).to.equal(true)
    end)
end)

Collider.describe("Middleware.Diagnostics.HandleListPlayers", function()
    Collider.it("prints a header and one row per player", function()
        local players = { FakePlayer(1, "Alice"), FakePlayer(2, "Bob") }
        local ok, _, lines = CaptureOutput(function()
            Middleware.Diagnostics.HandleListPlayers(players)
        end)
        Collider.expect(ok).to.equal(true)
        Collider.expect(HasLineStartingWith(lines, "=== Connected Players (2) ===")).to.equal(true)
        local has_alice = false
        local has_bob = false
        for _, line in ipairs(lines) do
            if line:find("ID: 1 | Name: Alice") then has_alice = true end
            if line:find("ID: 2 | Name: Bob") then has_bob = true end
        end
        Collider.expect(has_alice).to.equal(true)
        Collider.expect(has_bob).to.equal(true)
    end)
end)

Collider.describe("Middleware.Diagnostics.HandleClientLuaRun", function()
    Collider.it("lists connected players when the target ID is not found", function()
        local ok, _, lines = CaptureOutput(function()
            Middleware.Diagnostics.HandleClientLuaRun(999, "Console.Log('x')")
        end)
        Collider.expect(ok).to.equal(true)
        Collider.expect(HasLineStartingWith(lines,
            "[error] [client_lua_run] Player ID 999 not found. Connected players:")).to.equal(true)
    end)
end)

Collider.describe("Middleware.Diagnostics.HandleServerStats", function()
    Collider.it("prints the server stats header", function()
        local ok, _, lines = CaptureOutput(function()
            Middleware.Diagnostics.HandleServerStats()
        end)
        Collider.expect(ok).to.equal(true)
        Collider.expect(HasLineStartingWith(lines, "=== Server Stats ===")).to.equal(true)
    end)
end)
