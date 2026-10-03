---🟦 Server
Collider.describe("Middleware request validation", function()
    Collider.it("accepts unsigned WebUI instance IDs", function()
        local request = { id = string.rep("a", 32), player = 1, ui = 2147483648, action = "inspect", expression = "" }
        Collider.expect(Middleware.IsValidRequest(request)).to.equal(true)
        request.ui = -1
        Collider.expect(Middleware.IsValidRequest(request)).to.equal(false)
    end)
    Collider.it("rejects command injection and malformed hex", function()
        Collider.expect(Middleware.DecodeRequest("ab;package reload all") == nil).to.equal(true)
        Collider.expect(Middleware.DecodeRequest("abc") == nil).to.equal(true)
        Collider.expect(Middleware.DecodeRequest("7b") == nil).to.equal(true)
    end)
    Collider.it("rejects unbounded expression and unknown action", function()
        local request = { id = string.rep("a", 32), player = 1, ui = 0, action = "eval", expression = string.rep("a", 8193) }
        Collider.expect(Middleware.IsValidRequest(request)).to.equal(false)
        request.expression = ""
        request.action = "execute-server-lua"
        Collider.expect(Middleware.IsValidRequest(request)).to.equal(false)
    end)
end)

---🟦 Server
Collider.describe("Middleware readiness bounds", function()
    Collider.it("throttles repeated Hello challenges", function()
        Collider.expect(Middleware.ShouldChallenge(nil, 1000)).to.equal(true)
        Collider.expect(Middleware.ShouldChallenge(1000, 1100)).to.equal(false)
        Collider.expect(Middleware.ShouldChallenge(1000, 1500)).to.equal(true)
    end)
    Collider.it("deduplicates Ready and rejects stale sessions", function()
        Collider.expect(Middleware.ShouldMarkReady("new", "old", false)).to.equal(false)
        Collider.expect(Middleware.ShouldMarkReady("new", "new", true)).to.equal(false)
        Collider.expect(Middleware.ShouldMarkReady("new", "new", false)).to.equal(true)
    end)
end)

---🟦 Server
Collider.describe("Middleware build verification validation", function()
    Collider.it("requires bounded canonical package names and content hashes", function()
        local request = { id = string.rep("a", 32), builds = { middleware = string.rep("b", 64) } }
        Collider.expect(Middleware.IsValidBuildRequest(request)).to.equal(true)
        request.builds = { ["../escape"] = string.rep("b", 64) }
        Collider.expect(Middleware.IsValidBuildRequest(request)).to.equal(false)
        request.builds = { middleware = "missing" }
        Collider.expect(Middleware.IsValidBuildRequest(request)).to.equal(false)
        request.builds = {}
        Collider.expect(Middleware.IsValidBuildRequest(request)).to.equal(false)
    end)

end)
