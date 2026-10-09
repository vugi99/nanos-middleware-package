-- Server/Tests/ReturnValuesTests.lua
-- Unit tests for the client result serialization and the player list
-- formatting used by the not-found error path.

local function FakePlayer(id, name)
    return { GetID = function() return id end, GetName = function() return name end }
end

Collider.describe("Middleware.Diagnostics.FormatReturnValues", function()
    Collider.it("stringifies a single scalar as before", function()
        Collider.expect(Middleware.Diagnostics.FormatReturnValues(table.pack(42))).to.equal("42")
    end)

    Collider.it("formats a single table value via FormatDumpSpecial", function()
        local result = Middleware.Diagnostics.FormatReturnValues(table.pack({ a = 1 }))
        Collider.expect(type(result)).to.equal("string")
        Collider.expect(result:find("a") ~= nil).to.equal(true)
    end)

    Collider.it("serializes multiple return values as a list", function()
        local result = Middleware.Diagnostics.FormatReturnValues(table.pack(1, 2, 3))
        Collider.expect(type(result)).to.equal("string")
        Collider.expect(result:find("1") ~= nil).to.equal(true)
        Collider.expect(result:find("2") ~= nil).to.equal(true)
        Collider.expect(result:find("3") ~= nil).to.equal(true)
    end)

    Collider.it("preserves nil holes in multi-value returns (table.pack)", function()
        local result = Middleware.Diagnostics.FormatReturnValues(table.pack(1, nil, 3))
        Collider.expect(type(result)).to.equal("string")
        Collider.expect(result:find("1") ~= nil).to.equal(true)
        Collider.expect(result:find("3") ~= nil).to.equal(true)
    end)

    Collider.it("reports OK when nothing is returned", function()
        Collider.expect(Middleware.Diagnostics.FormatReturnValues(table.pack())).to.equal("OK (No return value)")
    end)
end)

Collider.describe("Middleware.Diagnostics.FormatPlayerList", function()
    Collider.it("lists IDs and names sorted numerically", function()
        local players = { FakePlayer(10, "Bob"), FakePlayer(2, "Alice") }
        local result = Middleware.Diagnostics.FormatPlayerList(players)
        Collider.expect(result).to.equal("2 (Alice), 10 (Bob)")
    end)

    Collider.it("handles an empty list", function()
        Collider.expect(Middleware.Diagnostics.FormatPlayerList({})).to.equal("")
    end)
end)
