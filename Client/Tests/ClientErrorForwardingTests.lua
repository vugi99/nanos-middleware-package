-- Client/Tests/ClientErrorForwardingTests.lua
-- Regressions and unit tests for client-side structured error queueing,
-- explicit expected-error scopes, batching, and budget enforcement.

Collider.describe("Middleware.Diagnostics.WithExpectedError", function()
    Collider.it("marks error reports within scope as expected and attaches scope context", function()
        local captured = nil
        Middleware.Diagnostics.WithExpectedError({ scope_id = "test-scope-1", command = "probe" }, function()
            local entry = Middleware.Diagnostics.CreateClientErrorEntry("simulated failure", LogType.Error)
            captured = entry
        end)

        Collider.expect(captured ~= nil).to.equal(true)
        ---@cast captured ClientErrorEntry
        Collider.expect(captured.expected).to.equal(true)
        Collider.expect(captured.scope_id).to.equal("test-scope-1")
        Collider.expect(captured.command).to.equal("probe")

        -- Outside scope, errors are not expected
        local outside = Middleware.Diagnostics.CreateClientErrorEntry("outside failure", LogType.Error)
        Collider.expect(outside.expected).to.equal(false)
        Collider.expect(outside.scope_id).to.equal(nil)
    end)

    Collider.it("restores parent scope on nested scopes", function()
        local parent_entry = nil
        local inner_entry = nil
        local after_entry = nil

        Middleware.Diagnostics.WithExpectedError({ scope_id = "parent" }, function()
            parent_entry = Middleware.Diagnostics.CreateClientErrorEntry("parent err", LogType.Error)
            Middleware.Diagnostics.WithExpectedError({ scope_id = "child" }, function()
                inner_entry = Middleware.Diagnostics.CreateClientErrorEntry("inner err", LogType.Error)
            end)
            after_entry = Middleware.Diagnostics.CreateClientErrorEntry("after err", LogType.Error)
        end)

        ---@cast parent_entry ClientErrorEntry
        ---@cast inner_entry ClientErrorEntry
        ---@cast after_entry ClientErrorEntry
        Collider.expect(parent_entry.scope_id).to.equal("parent")
        Collider.expect(inner_entry.scope_id).to.equal("child")
        Collider.expect(after_entry.scope_id).to.equal("parent")
    end)

    Collider.it("restores scope even if the callback throws an error", function()
        local ok = pcall(function()
            Middleware.Diagnostics.WithExpectedError({ scope_id = "failing" }, function()
                error("deliberate boom")
            end)
        end)
        Collider.expect(ok).to.equal(false)

        local entry = Middleware.Diagnostics.CreateClientErrorEntry("post-failure", LogType.Error)
        Collider.expect(entry.expected).to.equal(false)
        Collider.expect(entry.scope_id).to.equal(nil)
    end)
end)

Collider.describe("Middleware.Diagnostics Client Queue and Batching", function()
    Collider.it("queues structured entries without collapsing them", function()
        Middleware.Diagnostics.ClearClientErrorBuffer()
        for i = 1, 3 do
            Middleware.Diagnostics.QueueClientErrorEntry({
                text = "error " .. i,
                severity = "Error",
                captured_at_ms = 1000 + i,
                sequence = i,
                origin = "runtime",
                expected = false,
                truncated = false,
            })
        end

        local buf = Middleware.Diagnostics.GetClientErrorBuffer()
        Collider.expect(#buf).to.equal(3)
        Collider.expect(buf[1].text).to.equal("error 1")
        Collider.expect(buf[3].text).to.equal("error 3")
        Middleware.Diagnostics.ClearClientErrorBuffer()
    end)

    Collider.it("caps buffer at max_queue and drops oldest entries on overflow", function()
        Middleware.Diagnostics.ClearClientErrorBuffer()
        for i = 1, 25 do
            Middleware.Diagnostics.QueueClientErrorEntry({
                text = "error " .. i,
                severity = "Error",
                captured_at_ms = 1000 + i,
                sequence = i,
                origin = "runtime",
                expected = false,
                truncated = false,
            })
        end

        local buf = Middleware.Diagnostics.GetClientErrorBuffer()
        Collider.expect(#buf).to.equal(20)
        -- Oldest 5 dropped, buffer starts at error 6
        Collider.expect(buf[1].text).to.equal("error 6")
        Collider.expect(buf[20].text).to.equal("error 25")
        Middleware.Diagnostics.ClearClientErrorBuffer()
    end)
end)
