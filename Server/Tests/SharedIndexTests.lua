-- Server/Tests/SharedIndexTests.lua
-- Unit tests for DumpTableSpecial / FormatDumpSpecial (Shared/Index.lua).

Collider.describe("DumpTableSpecial", function()
    Collider.it("returns the tostring form for nil and primitives", function()
        Collider.expect(Middleware.Diagnostics.DumpTableSpecial(nil)).to.equal("nil")
        Collider.expect(Middleware.Diagnostics.DumpTableSpecial(42)).to.equal("42")
        Collider.expect(Middleware.Diagnostics.DumpTableSpecial("hi")).to.equal("hi")
        Collider.expect(Middleware.Diagnostics.DumpTableSpecial(true)).to.equal("true")
    end)

    Collider.it("keeps nested table keys at depth", function()
        local cleaned = Middleware.Diagnostics.DumpTableSpecial({ outer = { inner = { key = 1 } } })
        Collider.expect(cleaned.outer ~= nil).to.equal(true)
        Collider.expect(cleaned.outer.inner ~= nil).to.equal(true)
        Collider.expect(cleaned.outer.inner.key).to.equal("1")
    end)

    Collider.it("handles circular references without infinite recursion", function()
        local t = { name = "root" }
        t.self = t
        local cleaned = Middleware.Diagnostics.DumpTableSpecial(t)
        Collider.expect(cleaned.self).to.equal("<circular reference>")
    end)

    Collider.it("exposes metatable fields under __metatable", function()
        local t = setmetatable({ a = 1 }, { __index = { b = 2 } })
        local cleaned = Middleware.Diagnostics.DumpTableSpecial(t)
        Collider.expect(cleaned.__metatable ~= nil).to.equal(true)
        Collider.expect(cleaned.__metatable.__index ~= nil).to.equal(true)
    end)

    Collider.it("dumps every metatable key without spurious entries", function()
        -- 2-key metatable: the first traversal bug dropped all keys after the
        -- first and emitted a spurious ["true"] entry instead.
        local t = setmetatable({ a = 1 }, {
            __index = { b = 2 },
            __len = function() return 3 end,
        })
        local cleaned = Middleware.Diagnostics.DumpTableSpecial(t)
        Collider.expect(cleaned.__metatable.__index ~= nil).to.equal(true)
        Collider.expect(cleaned.__metatable.__len ~= nil).to.equal(true)
        Collider.expect(cleaned.__metatable["true"] == nil).to.equal(true)
        Collider.expect(cleaned.__metatable["false"] == nil).to.equal(true)
    end)

    Collider.it("traverses fake Nanos entity getters", function()
        local fake_entity = {
            GetID = function() return 7 end,
            GetName = function() return "Alice" end,
            IsValid = function() return true end,
        }
        local cleaned = Middleware.Diagnostics.DumpTableSpecial(fake_entity)
        Collider.expect(cleaned.ID).to.equal("7")
        Collider.expect(cleaned.Name).to.equal("Alice")
    end)
end)

Collider.describe("FormatDumpSpecial", function()
    Collider.it("dumps a table via NanosTable.Dump containing its keys", function()
        local result = Middleware.Diagnostics.FormatDumpSpecial({ a = 1 })
        Collider.expect(type(result)).to.equal("string")
        Collider.expect(result:find("a") ~= nil).to.equal(true)
    end)

    Collider.it("stringifies a primitive", function()
        Collider.expect(Middleware.Diagnostics.FormatDumpSpecial(42)).to.equal("42")
    end)
end)
