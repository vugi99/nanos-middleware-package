-- Client/Tests/ClientCommandOutputTests.lua
---@diagnostic disable: duplicate-set-field
-- Captures client command output through the Middleware.Diagnostics.Log/Error output
-- layer: the extracted client handlers are invoked directly while the
-- wrappers are patched, then restored in ALL paths (xpcall).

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

Collider.describe("Middleware.Diagnostics.HandleClientStats", function()
    Collider.it("prints the client stats header and WebUI count line", function()
        local ok, _, lines = CaptureOutput(function()
            Middleware.Diagnostics.HandleClientStats()
        end)
        Collider.expect(ok).to.equal(true)
        Collider.expect(HasLineStartingWith(lines, "=== Client Stats ===")).to.equal(true)
        local has_location = false
        local has_webui = false
        for _, line in ipairs(lines) do
            if line:find("Character Location:") then has_location = true end
            if line:find("Active WebUI Instances:") then has_webui = true end
        end
        Collider.expect(has_location).to.equal(true)
        Collider.expect(has_webui).to.equal(true)
    end)
end)

Collider.describe("Middleware.Diagnostics.HandleClientDumpSpecial", function()
    Collider.it("dumps an expression via FormatDumpSpecial", function()
        local ok, _, lines = CaptureOutput(function()
            Middleware.Diagnostics.HandleClientDumpSpecial("{ __type = 'x' }")
        end)
        Collider.expect(ok).to.equal(true)
        local has_dump = false
        for _, line in ipairs(lines) do
            if line:sub(1, #"[client_dump_special]") == "[client_dump_special]" then
                has_dump = true
            end
        end
        Collider.expect(has_dump).to.equal(true)
    end)
end)

Collider.describe("Middleware.Diagnostics.HandleClientLuaRun", function()
    Collider.it("reports all three values of a multi-value result", function()
        local ok, _, lines = CaptureOutput(function()
            Middleware.Diagnostics.HandleClientLuaRun("return 1, 2, 3")
        end)
        Collider.expect(ok).to.equal(true)
        Collider.expect(HasLineStartingWith(lines, "[client_lua_run] Executing local client code: return 1, 2, 3")).to.equal(true)
        local result_line = ""
        for _, line in ipairs(lines) do
            if line:sub(1, #"[client_lua_run] Result:") == "[client_lua_run] Result:" then
                result_line = line
            end
        end
        Collider.expect(result_line ~= "").to.equal(true)
        Collider.expect(result_line:find("1") ~= nil).to.equal(true)
        Collider.expect(result_line:find("2") ~= nil).to.equal(true)
        Collider.expect(result_line:find("3") ~= nil).to.equal(true)
    end)
end)
