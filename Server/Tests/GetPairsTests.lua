-- Server/Tests/GetPairsTests.lua
-- Covers Middleware.Diagnostics.FindPlayerById against a regular array and a
-- proxy-like table (no array part) that mimics a native GetPairs() result.

local function FakePlayer(id, name)
    return { GetID = function() return id end, GetName = function() return name end }
end

Collider.describe("Middleware.Diagnostics.FindPlayerById", function()
    Collider.it("finds a player by ID in a regular array table", function()
        local players = { FakePlayer(1, "Alice"), FakePlayer(2, "Bob") }
        local found = Middleware.Diagnostics.FindPlayerById(players, 2)
        Collider.expect(found).to.equal(players[2])
    end)

    Collider.it("returns nil when the ID is absent", function()
        local players = { FakePlayer(1, "Alice") }
        Collider.expect(Middleware.Diagnostics.FindPlayerById(players, 42)).to.equal(nil)
    end)

    Collider.it("iterates a proxy-like table (no array part + __len) and still finds the entry", function()
        -- Mimics a native GetPairs() result: no array part (so ipairs() stops
        -- at index 1), __len reports the count, and pairs() walks the raw keys.
        local proxy = setmetatable({}, {
            __len = function() return 2 end,
        })
        proxy["a"] = FakePlayer(1, "Alice")
        proxy["b"] = FakePlayer(2, "Bob")
        local found = Middleware.Diagnostics.FindPlayerById(proxy, 2)
        Collider.expect(found).to.equal(proxy["b"])
    end)
end)
