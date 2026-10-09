-- Server/Tests/ClientLoadErrorTests.lua
---@diagnostic disable: deprecated
-- Regressions and unit tests for client error classification, envelope validation,
-- neutral formatting, clock domains, and shared rate limiting.

Collider.describe("Middleware.Diagnostics.ShouldForwardLogType", function()
    Collider.it("forwards Error, ScriptingError and Fatal", function()
        Collider.expect(Middleware.Diagnostics.ShouldForwardLogType(LogType.Error)).to.equal(true)
        Collider.expect(Middleware.Diagnostics.ShouldForwardLogType(LogType.ScriptingError)).to.equal(true)
        Collider.expect(Middleware.Diagnostics.ShouldForwardLogType(LogType.Fatal)).to.equal(true)
    end)

    Collider.it("does NOT forward Display, Warning, Debug or Verbose", function()
        Collider.expect(Middleware.Diagnostics.ShouldForwardLogType(LogType.Display)).to.equal(false)
        Collider.expect(Middleware.Diagnostics.ShouldForwardLogType(LogType.Warning)).to.equal(false)
        Collider.expect(Middleware.Diagnostics.ShouldForwardLogType(LogType.Debug)).to.equal(false)
        Collider.expect(Middleware.Diagnostics.ShouldForwardLogType(LogType.Verbose)).to.equal(false)
    end)
end)

Collider.describe("Middleware.Diagnostics.ShouldForwardErrorNow", function()
    Collider.it("allows the first report immediately", function()
        Collider.expect(Middleware.Diagnostics.ShouldForwardErrorNow(nil, 1000)).to.equal(true)
    end)

    Collider.it("blocks reports inside the cooldown window", function()
        Collider.expect(Middleware.Diagnostics.ShouldForwardErrorNow(1000, 3000, 5000)).to.equal(false)
    end)

    Collider.it("allows reports after the cooldown elapsed", function()
        Collider.expect(Middleware.Diagnostics.ShouldForwardErrorNow(1000, 7000, 5000)).to.equal(true)
    end)
end)

Collider.describe("Middleware.Diagnostics.GetErrorConfig", function()
    Collider.it("exposes the rate-limit bounds", function()
        local config = Middleware.Diagnostics.GetErrorConfig()
        Collider.expect(config.cooldown_ms).to.equal(5000)
        Collider.expect(config.max_batch).to.equal(5)
        Collider.expect(config.max_queue).to.equal(20)
        Collider.expect(config.max_len).to.equal(2000)
        Collider.expect(config.max_context_len).to.equal(128)
    end)
end)

Collider.describe("Middleware.Diagnostics.FormatClientLoadError (legacy compatibility)", function()
    Collider.it("uses neutral runtime error label instead of load error", function()
        local formatted = Middleware.Diagnostics.FormatClientLoadError("Alice", "something broke")
        Collider.expect(formatted:find("Client runtime error from Alice:") ~= nil).to.equal(true)
        Collider.expect(formatted:find("Client load error") == nil).to.equal(true)
    end)

    Collider.it("truncates over-long messages", function()
        local long = string.rep("x", 5000)
        local formatted = Middleware.Diagnostics.FormatClientLoadError("Bob", long)
        Collider.expect(#formatted < 3000).to.equal(true)
        Collider.expect(formatted:find("Bob") ~= nil).to.equal(true)
    end)
end)

Collider.describe("Middleware.Diagnostics.FormatClientError", function()
    Collider.it("formats a normal runtime error with neutral label and metadata", function()
        local entry = {
            text = "attempt to index a nil value (field 'Health')",
            severity = "ScriptingError",
            captured_at_ms = 1000,
            sequence = 1,
            origin = "runtime",
            expected = false,
            truncated = false,
        }
        local formatted = Middleware.Diagnostics.FormatClientError("Alice (ID: 1)", entry, 1050, 1100)
        Collider.expect(formatted:find("Client runtime error from Alice %(ID: 1%):") ~= nil).to.equal(true)
        Collider.expect(formatted:find("Captured: 1000 ms %(client%)") ~= nil).to.equal(true)
        Collider.expect(formatted:find("Sent: 1050 ms %(client%)") ~= nil).to.equal(true)
        Collider.expect(formatted:find("Received: 1100 ms %(server%)") ~= nil).to.equal(true)
        Collider.expect(formatted:find("attempt to index a nil value") ~= nil).to.equal(true)
    end)

    Collider.it("formats an expected error with expected diagnostic label", function()
        local entry = {
            text = "expected probe error",
            severity = "Error",
            captured_at_ms = 2000,
            sequence = 2,
            origin = "probe",
            expected = true,
            scope_id = "probe-42",
            truncated = false,
        }
        local formatted = Middleware.Diagnostics.FormatClientError("Bob (ID: 2)", entry, 2010, 2020)
        Collider.expect(formatted:find("Expected client diagnostic from Bob %(ID: 2%):") ~= nil).to.equal(true)
        Collider.expect(formatted:find("scope_id=probe%-42") ~= nil).to.equal(true)
    end)

    Collider.it("appends truncated marker when entry is truncated", function()
        local entry = {
            text = "long trace...",
            severity = "ScriptingError",
            captured_at_ms = 3000,
            sequence = 3,
            origin = "runtime",
            expected = false,
            truncated = true,
        }
        local formatted = Middleware.Diagnostics.FormatClientError("Charlie (ID: 3)", entry, 3010, 3020)
        Collider.expect(formatted:find("%[truncated%]") ~= nil).to.equal(true)
    end)
end)

Collider.describe("Middleware.Diagnostics.ValidateClientErrorEnvelope", function()
    Collider.it("validates a compliant envelope and entries", function()
        local env = {
            version = 1,
            sent_at_ms = 12345,
            entries = {
                {
                    text = "nil error",
                    severity = "ScriptingError",
                    captured_at_ms = 12300,
                    sequence = 1,
                    origin = "runtime",
                    expected = false,
                    truncated = false,
                    scope_id = "test-1",
                }
            }
        }
        local ok, validated = Middleware.Diagnostics.ValidateClientErrorEnvelope(env)
        Collider.expect(ok).to.equal(true)
        ---@cast validated table
        Collider.expect(#validated.entries).to.equal(1)
    end)

    Collider.it("rejects an envelope with invalid version or missing fields", function()
        Collider.expect(Middleware.Diagnostics.ValidateClientErrorEnvelope({ version = 2, sent_at_ms = 100, entries = {} })).to.equal(false)
        Collider.expect(Middleware.Diagnostics.ValidateClientErrorEnvelope({ version = 1, sent_at_ms = "bad", entries = {} })).to.equal(false)
        ---@diagnostic disable-next-line: param-type-mismatch
        Collider.expect(Middleware.Diagnostics.ValidateClientErrorEnvelope("not a table")).to.equal(false)
    end)

    Collider.it("rejects entries with unrecognized severity, unknown origin, or oversize context", function()
        local bad_severity = {
            version = 1,
            sent_at_ms = 100,
            entries = {
                { text = "err", severity = "Notice", captured_at_ms = 100, sequence = 1, origin = "runtime", expected = false, truncated = false }
            }
        }
        Collider.expect(Middleware.Diagnostics.ValidateClientErrorEnvelope(bad_severity)).to.equal(false)

        local bad_context = {
            version = 1,
            sent_at_ms = 100,
            entries = {
                {
                    text = "err",
                    severity = "Error",
                    captured_at_ms = 100,
                    sequence = 1,
                    origin = "runtime",
                    expected = false,
                    truncated = false,
                    command = string.rep("a", 200), -- > 128 bytes
                }
            }
        }
        Collider.expect(Middleware.Diagnostics.ValidateClientErrorEnvelope(bad_context)).to.equal(false)
    end)
end)


Collider.describe("Middleware forwarded error bounds", function()
    Collider.it("rejects oversized error text at the server boundary", function()
        local entry = { text = string.rep("x", 2001), severity = "Error", captured_at_ms = 100,
            sequence = 1, origin = "runtime", expected = false, truncated = false }
        Collider.expect(Middleware.Diagnostics.ValidateClientErrorEntry(entry)).to.equal(false)
        entry.text = string.rep("x", 2000)
        Collider.expect(Middleware.Diagnostics.ValidateClientErrorEntry(entry)).to.equal(true)
    end)
end)
