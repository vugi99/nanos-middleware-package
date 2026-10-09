-- Client/Tests/ClientEvalTests.lua
-- Client-side eval tests: proves the client runs the same shared EvalSnippet
-- core as the server, plus the metatable-dump path.

Collider.describe("Middleware.Diagnostics.EvalSnippet (client)", function()
    Collider.it("returns a packed single value", function()
        local ok, ret_vals = Middleware.Diagnostics.EvalSnippet("return 5", "client_lua")
        Collider.expect(ok).to.equal(true)
        Collider.expect(ret_vals.n).to.equal(1)
        Collider.expect(ret_vals[1]).to.equal(5)
    end)

    Collider.it("packs multiple return values", function()
        local ok, ret_vals = Middleware.Diagnostics.EvalSnippet("return 1, 2, 3", "client_lua")
        Collider.expect(ok).to.equal(true)
        Collider.expect(ret_vals.n).to.equal(3)
        Collider.expect(ret_vals[1]).to.equal(1)
        Collider.expect(ret_vals[3]).to.equal(3)
    end)

    Collider.it("reports syntax errors with the Syntax Error prefix", function()
        local ok, err = Middleware.Diagnostics.EvalSnippet("local x = =", "client_lua")
        Collider.expect(ok).to.equal(false)
        ---@cast err string
        Collider.expect(err:find("Syntax Error:", 1, true) ~= nil).to.equal(true)
    end)

    Collider.it("reports runtime errors with the Runtime Error prefix", function()
        local ok, err = Middleware.Diagnostics.EvalSnippet("error('boom')", "client_lua")
        Collider.expect(ok).to.equal(false)
        ---@cast err string
        Collider.expect(err:find("Runtime Error:", 1, true) ~= nil).to.equal(true)
    end)
end)

Collider.describe("FormatDumpSpecial metatable path (client)", function()
    Collider.it("dumps a metatable object containing __metatable", function()
        local obj = setmetatable({}, { __index = {} })
        local result = Middleware.Diagnostics.FormatDumpSpecial(obj)
        Collider.expect(type(result)).to.equal("string")
        Collider.expect(result:find("__metatable") ~= nil).to.equal(true)
    end)
end)
