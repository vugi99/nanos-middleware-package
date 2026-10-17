---@diagnostic disable: duplicate-set-field
-- Server/Tests/EvalTests.lua
-- Unit tests for Middleware.Diagnostics.EvalSnippet (shared eval core).

Collider.describe("Middleware.Diagnostics.EvalSnippet", function()
    Collider.it("rejects an empty code string", function()
        local ok, err = Middleware.Diagnostics.EvalSnippet("", "lua_run")
        Collider.expect(ok).to.equal(false)
        Collider.expect(err).to.equal("Empty code string")
    end)

    Collider.it("reports syntax errors with the Syntax Error prefix", function()
        local ok, err = Middleware.Diagnostics.EvalSnippet("local x = =", "lua_run")
        Collider.expect(ok).to.equal(false)
        ---@cast err string
        Collider.expect(err:find("Syntax Error:", 1, true) ~= nil).to.equal(true)
    end)

    Collider.it("reports runtime errors with the Runtime Error prefix", function()
        local ok, err = Middleware.Diagnostics.EvalSnippet("error('boom')", "lua_run")
        Collider.expect(ok).to.equal(false)
        ---@cast err string
        Collider.expect(err:find("Runtime Error:", 1, true) ~= nil).to.equal(true)
    end)

    Collider.it("returns a packed single value", function()
        local ok, ret_vals = Middleware.Diagnostics.EvalSnippet("return 5", "lua_run")
        Collider.expect(ok).to.equal(true)
        Collider.expect(ret_vals.n).to.equal(1)
        Collider.expect(ret_vals[1]).to.equal(5)
    end)

    Collider.it("packs multiple return values", function()
        local ok, ret_vals = Middleware.Diagnostics.EvalSnippet("return 1, 2, 3", "lua_run")
        Collider.expect(ok).to.equal(true)
        Collider.expect(ret_vals.n).to.equal(3)
        Collider.expect(ret_vals[1]).to.equal(1)
        Collider.expect(ret_vals[3]).to.equal(3)
    end)

    Collider.it("preserves nil holes via table.pack", function()
        local ok, ret_vals = Middleware.Diagnostics.EvalSnippet("return 1, nil, 3", "lua_run")
        Collider.expect(ok).to.equal(true)
        Collider.expect(ret_vals.n).to.equal(3)
        Collider.expect(ret_vals[1]).to.equal(1)
        Collider.expect(ret_vals[3]).to.equal(3)
    end)

    Collider.it("packs zero return values", function()
        local ok, ret_vals = Middleware.Diagnostics.EvalSnippet("local x = 1", "lua_run")
        Collider.expect(ok).to.equal(true)
        Collider.expect(ret_vals.n).to.equal(0)
    end)

    Collider.it("returns tables by value", function()
        local ok, ret_vals = Middleware.Diagnostics.EvalSnippet("return { a = 1 }", "lua_run")
        Collider.expect(ok).to.equal(true)
        Collider.expect(ret_vals[1].a).to.equal(1)
    end)
end)

Collider.describe("Middleware evaluation loader compatibility", function()
    Collider.it("accepts raw chunks and preserves handled loader failures", function()
        local package_api = {
            LoadFile = function(path)
                -- Engine 1.158 returns a C loader after logging a compile failure.
                -- math.sin remains a native C function in Collider's sandbox too.
                if path == "bad.lua" then return math.sin end
                return load("return 42")
            end,
            Require = function() return 42 end,
        }
        local loaded, result = Middleware.Diagnostics.EvalSnippet(
            'return Package.LoadFile("valid.lua")()', "lua_run", package_api)
        Collider.expect(loaded).to.equal(true)
        Collider.expect(result[1]).to.equal(42)
        local required, value = Middleware.Diagnostics.EvalSnippet(
            'return Package.Require("valid.lua")', "lua_run", package_api)
        Collider.expect(required).to.equal(true)
        Collider.expect(value[1]).to.equal(42)
        local handled, output = Middleware.Diagnostics.EvalSnippet(
            'pcall(Package.LoadFile, "bad.lua"); return "handled"', "lua_run", package_api)
        Collider.expect(handled).to.equal(true)
        Collider.expect(output[1]).to.equal("handled")
        local failed, _, code = Middleware.Diagnostics.EvalSnippet(
            'Package.LoadFile("bad.lua")', "lua_run", package_api)
        Collider.expect(failed).to.equal(false)
        Collider.expect(code).to.equal("LUA_COMPILE_ERROR")
        local runtime, _, runtime_code = Middleware.Diagnostics.EvalSnippet(
            'pcall(Package.LoadFile, "bad.lua"); error("later failure")', "lua_run", package_api)
        Collider.expect(runtime).to.equal(false)
        Collider.expect(runtime_code).to.equal("LUA_RUNTIME_ERROR")
    end)
    Collider.it("keeps Package assignment local to the snippet", function()
        local original = Package
        local ok = Middleware.Diagnostics.EvalSnippet('Package = {}; return true', "lua_run")
        Collider.expect(ok).to.equal(true)
        Collider.expect(Package == original).to.equal(true)
    end)
    Collider.it("evaluates globals and relative loaders in a selected package", function()
        local name = "middleware-eval-test-fixture"
        local env = { value = 41, Package = {
            GetName = function() return name end,
            Require = function(path) return "fixture:" .. path end,
        } }
        local export_name = "_" .. name .. "_ENV"
        local previous_export = rawget(_G, export_name)
        local original_loaded = Server.IsPackageLoaded
        rawset(_G, export_name, env)
        Server.IsPackageLoaded = function(package_name) return package_name == name end
        local ok, result = Middleware.Diagnostics.EvalSnippet(
            'value = value + 1; return value, Package.GetName(), Package.Require("relative")',
            "lua_run", nil, name)
        rawset(_G, export_name, previous_export)
        Server.IsPackageLoaded = original_loaded
        Collider.expect(ok).to.equal(true)
        Collider.expect(result[1]).to.equal(42)
        Collider.expect(result[2]).to.equal(name)
        Collider.expect(result[3]).to.equal("fixture:" .. name .. "/relative")
        Collider.expect(env.value).to.equal(42)
    end)

    Collider.it("returns a structured failure when the selected package is absent", function()
        local report = Middleware.Diagnostics.RunCommand("lua_run", { "return 1" }, nil,
            "middleware-eval-nonexistent-package")
        Collider.expect(report.Failed).to.equal(true)
        Collider.expect(report.ErrorCode).to.equal("PACKAGE_NOT_LOADED")
    end)

end)
