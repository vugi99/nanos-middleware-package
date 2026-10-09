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
