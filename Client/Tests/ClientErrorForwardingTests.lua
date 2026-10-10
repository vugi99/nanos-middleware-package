-- Client/Tests/ClientErrorForwardingTests.lua
-- Regressions and unit tests for client-side structured error queueing,
-- explicit expected-error scopes, batching, and budget enforcement.

Collider.describe("Middleware.Diagnostics.WithExpectedError", function()
    Collider.it("marks only explicitly reported errors as expected", function()
        local native_entry = nil
        local expected_entry = nil
        Middleware.Diagnostics.WithExpectedError({ scope_id = "test-scope-1", command = "probe" }, function()
            -- A native callback has no ownership token, even while a scope is active.
            native_entry = Middleware.Diagnostics.CreateClientRuntimeErrorEntry("unrelated native failure", LogType.Error)
            expected_entry = Middleware.Diagnostics.CreateExpectedClientErrorEntry("owned probe failure", LogType.Error)
        end)

        Collider.expect(native_entry ~= nil).to.equal(true)
        ---@cast native_entry ClientErrorEntry
        Collider.expect(native_entry.expected).to.equal(false)
        Collider.expect(native_entry.scope_id).to.equal(nil)
        Collider.expect(expected_entry ~= nil).to.equal(true)
        ---@cast expected_entry ClientErrorEntry
        Collider.expect(expected_entry.expected).to.equal(true)
        Collider.expect(expected_entry.scope_id).to.equal("test-scope-1")
        Collider.expect(expected_entry.command).to.equal("probe")

        -- Outside scope, errors are not expected
        local outside = Middleware.Diagnostics.CreateClientErrorEntry("outside failure", LogType.Error)
        Collider.expect(outside.expected).to.equal(false)
        Collider.expect(outside.scope_id).to.equal(nil)
        Collider.expect(Middleware.Diagnostics.CreateExpectedClientErrorEntry("unowned", LogType.Error)).to.equal(nil)
    end)

    Collider.it("keeps native log delivery unowned whether it arrives inside or after a scope", function()
        local inside = nil
        Middleware.Diagnostics.WithExpectedError({ scope_id = "timing-probe" }, function()
            inside = Middleware.Diagnostics.CreateClientRuntimeErrorEntry("native inside", LogType.ScriptingError)
        end)
        local after = Middleware.Diagnostics.CreateClientRuntimeErrorEntry("native after", LogType.ScriptingError)
        ---@cast inside ClientErrorEntry
        ---@cast after ClientErrorEntry
        Collider.expect(inside.expected).to.equal(false)
        Collider.expect(inside.origin).to.equal("runtime")
        Collider.expect(inside.scope_id).to.equal(nil)
        Collider.expect(after.expected).to.equal(false)
        Collider.expect(after.scope_id).to.equal(nil)
    end)

    Collider.it("restores parent scope on nested scopes", function()
        local parent_entry = nil
        local inner_entry = nil
        local after_entry = nil

        Middleware.Diagnostics.WithExpectedError({ scope_id = "parent" }, function()
            parent_entry = Middleware.Diagnostics.CreateExpectedClientErrorEntry("parent err", LogType.Error)
            Middleware.Diagnostics.WithExpectedError({ scope_id = "child" }, function()
                inner_entry = Middleware.Diagnostics.CreateExpectedClientErrorEntry("inner err", LogType.Error)
            end)
            after_entry = Middleware.Diagnostics.CreateExpectedClientErrorEntry("after err", LogType.Error)
        end)

        ---@cast parent_entry ClientErrorEntry
        ---@cast inner_entry ClientErrorEntry
        ---@cast after_entry ClientErrorEntry
        Collider.expect(parent_entry.scope_id).to.equal("parent")
        Collider.expect(inner_entry.scope_id).to.equal("child")
        Collider.expect(after_entry.scope_id).to.equal("parent")
    end)

    Collider.it("keeps explicit command context independent of expected-error state", function()
        local entry = Middleware.Diagnostics.CreateClientErrorEntry("command error", LogType.Error, "command", {
            command = "client_lua_run",
            execution_id = "request-7",
        })
        Collider.expect(entry.expected).to.equal(false)
        Collider.expect(entry.command).to.equal("client_lua_run")
        Collider.expect(entry.execution_id).to.equal("request-7")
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

Collider.describe("Middleware.Diagnostics.BuildClientErrorBatch", function()
    Collider.it("keeps every entry nonempty and visibly truncates within the aggregate budget", function()
        local entries = {}
        for i = 1, 5 do
            entries[i] = Middleware.Diagnostics.CreateClientErrorEntry(string.rep("x", 2000), LogType.Error, nil, {
                command = "client_lua_run",
                execution_id = "run-" .. i,
            })
        end

        local batch = Middleware.Diagnostics.BuildClientErrorBatch(entries, 5, 2000)
        Collider.expect(#batch).to.equal(5)
        local aggregate_bytes = 0
        for i, entry in ipairs(batch) do
            aggregate_bytes = aggregate_bytes + #entry.text
            Collider.expect(#entry.text > 0).to.equal(true)
            Collider.expect(entry.truncated).to.equal(true)
            Collider.expect(entry.text:sub(-12)).to.equal(" [truncated]")
            Collider.expect(entry.execution_id).to.equal("run-" .. i)
            Collider.expect(entry.command).to.equal("client_lua_run")
        end
        Collider.expect(aggregate_bytes <= 2000).to.equal(true)
        local valid = Middleware.Diagnostics.ValidateClientErrorEnvelope({
            version = 1,
            sent_at_ms = 5000,
            entries = batch,
        })
        Collider.expect(valid).to.equal(true)
    end)

    Collider.it("preserves exact text when the batch fits the budget", function()
        local entries = {
            Middleware.Diagnostics.CreateClientErrorEntry(string.rep("a", 1000), LogType.Error),
            Middleware.Diagnostics.CreateClientErrorEntry(string.rep("b", 1000), LogType.Error),
        }
        local batch = Middleware.Diagnostics.BuildClientErrorBatch(entries, 5, 2000)
        Collider.expect(#batch[1].text).to.equal(1000)
        Collider.expect(#batch[2].text).to.equal(1000)
        Collider.expect(batch[1].truncated).to.equal(false)
        Collider.expect(batch[2].truncated).to.equal(false)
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
