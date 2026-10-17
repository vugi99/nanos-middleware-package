-- Client/Tests/ClientReplyTransportTests.lua
-- Task 008 regressions: the client diagnostic reply must travel through the
-- middleware-owned sender captured at package load. An evaluated body that
-- replaces the public Events.CallRemote entry must not remove the reply path.
-- Each case replaces both senders for its duration and restores the exact
-- originals in every path before asserting.

local REPLY_EVENT = "Middleware:ClientLuaResult"
local REPLY_REQUEST_ID = string.rep("a", 32)

---Runs fn with recording senders on the private reply seam and the public
---Events.CallRemote entry, then restores both exact originals. The native
---Events table only accepts raw writes, so both the stub and its restoration
---use rawset.
---@param fn function
---@return boolean ok
---@return any err
---@return table[] replies Private-seam calls (table.pack'd argument lists)
---@return table[] public_calls Public-entry calls (table.pack'd argument lists)
local function WithRecordingSenders(fn)
    local replies = {}
    local public_calls = {}
    local previous_sender = Middleware.Diagnostics.ClientReplySender
    local previous_remote = Events.CallRemote
    local ok, err = xpcall(function()
        Middleware.Diagnostics.ClientReplySender = function(...)
            table.insert(replies, table.pack(...))
        end
        rawset(Events, "CallRemote", function(...)
            table.insert(public_calls, table.pack(...))
        end)
        fn()
    end, debug.traceback)
    rawset(Events, "CallRemote", previous_remote)
    Middleware.Diagnostics.ClientReplySender = previous_sender
    return ok, err, replies, public_calls
end

---Sends one diagnostic request through the extracted handler while both
---senders are recording.
---@param server_session any
---@param request_id any
---@param source any
---@param package_name any
---@return boolean ok
---@return any err
---@return table[] replies
---@return table[] public_calls
local function SubmitDiagnostic(server_session, request_id, source, package_name)
    return WithRecordingSenders(function()
        Middleware.Diagnostics.HandleClientLuaRequest(server_session, request_id, source, package_name)
    end)
end

Collider.describe("Middleware.Diagnostics.HandleClientLuaRequest reply transport", function()
    Collider.it("delivers the correlated reply while the diagnostic body shadows Events.CallRemote", function()
        local session = Middleware.GetRuntimeSession()
        ---@cast session string
        local original_remote = Events.CallRemote
        local recorder_before = nil
        local shadow_after = nil
        local ok, err, replies, public_calls = WithRecordingSenders(function()
            recorder_before = rawget(Events, "CallRemote")
            Middleware.Diagnostics.HandleClientLuaRequest(session, REPLY_REQUEST_ID,
                "rawset(Events, 'CallRemote', function()"
                    .. " error('public CallRemote must not carry the diagnostic reply') end)"
                    .. " return 'shadowed-ok'")
            shadow_after = rawget(Events, "CallRemote")
        end)
        if not ok then
            Console.Error("[008] shadowed reply case raised: %s", tostring(err))
        end
        Collider.expect(ok).to.equal(true)
        -- The evaluated body replaced the public entry and its replacement was
        -- still installed when the handler emitted the reply.
        Collider.expect(shadow_after ~= nil).to.equal(true)
        Collider.expect(shadow_after == recorder_before).to.equal(false)
        Collider.expect(shadow_after == original_remote).to.equal(false)
        Collider.expect(#public_calls).to.equal(0)
        Collider.expect(#replies).to.equal(1)
        local reply = replies[1]
        Collider.expect(reply.n).to.equal(8)
        Collider.expect(reply[1]).to.equal(REPLY_EVENT)
        Collider.expect(reply[2]).to.equal(Reliability.Reliable)
        Collider.expect(reply[3]).to.equal(session)
        Collider.expect(reply[4]).to.equal(REPLY_REQUEST_ID)
        Collider.expect(reply[5]).to.equal(true)
        Collider.expect(reply[6]).to.equal("shadowed-ok")
        Collider.expect(reply[7]).to.equal(false)
        Collider.expect(reply[8]).to.equal(nil)
    end)

    Collider.it("keeps the string, table, empty and truncation result contracts", function()
        local session = Middleware.GetRuntimeSession()

        local string_ok, _, string_replies = SubmitDiagnostic(session, REPLY_REQUEST_ID, "return 'plain'")
        Collider.expect(string_ok).to.equal(true)
        Collider.expect(#string_replies).to.equal(1)
        Collider.expect(string_replies[1][5]).to.equal(true)
        Collider.expect(string_replies[1][6]).to.equal("plain")
        Collider.expect(string_replies[1][7]).to.equal(false)

        local empty_ok, _, empty_replies = SubmitDiagnostic(session, REPLY_REQUEST_ID, "local unused = 1")
        Collider.expect(empty_ok).to.equal(true)
        Collider.expect(#empty_replies).to.equal(1)
        Collider.expect(empty_replies[1][5]).to.equal(true)
        Collider.expect(empty_replies[1][6]).to.equal("OK (No return value)")

        local table_ok, _, table_replies = SubmitDiagnostic(session, REPLY_REQUEST_ID, "return { marker = 'dump-me' }")
        Collider.expect(table_ok).to.equal(true)
        Collider.expect(#table_replies).to.equal(1)
        Collider.expect(table_replies[1][5]).to.equal(true)
        ---@cast table_replies table[]
        Collider.expect(table_replies[1][6]:find("dump%-me") ~= nil).to.equal(true)

        local long_ok, _, long_replies = SubmitDiagnostic(session, REPLY_REQUEST_ID, "return string.rep('x', 9000)")
        Collider.expect(long_ok).to.equal(true)
        Collider.expect(#long_replies).to.equal(1)
        Collider.expect(long_replies[1][5]).to.equal(true)
        Collider.expect(#long_replies[1][6]).to.equal(8192)
        Collider.expect(long_replies[1][7]).to.equal(true)
    end)

    Collider.it("keeps the compile and runtime failure codes", function()
        local session = Middleware.GetRuntimeSession()

        local compile_ok, _, compile_replies = SubmitDiagnostic(session, REPLY_REQUEST_ID, "return )")
        Collider.expect(compile_ok).to.equal(true)
        Collider.expect(#compile_replies).to.equal(1)
        Collider.expect(compile_replies[1][5]).to.equal(false)
        Collider.expect(compile_replies[1][8]).to.equal("LUA_COMPILE_ERROR")
        ---@cast compile_replies table[]
        Collider.expect(compile_replies[1][6]:find("Syntax Error", 1, true) ~= nil).to.equal(true)

        local runtime_ok, _, runtime_replies = SubmitDiagnostic(session, REPLY_REQUEST_ID, "error('owned failure')")
        Collider.expect(runtime_ok).to.equal(true)
        Collider.expect(#runtime_replies).to.equal(1)
        Collider.expect(runtime_replies[1][5]).to.equal(false)
        Collider.expect(runtime_replies[1][8]).to.equal("LUA_RUNTIME_ERROR")
        ---@cast runtime_replies table[]
        Collider.expect(runtime_replies[1][6]:find("Runtime Error", 1, true) ~= nil).to.equal(true)
    end)

    Collider.it("rejects stale, malformed and unbounded requests without emitting a reply", function()
        local session = Middleware.GetRuntimeSession()
        local cases = {
            { session = session, request_id = string.rep("a", 31), source = "return 1" },
            { session = session, request_id = string.rep("g", 32), source = "return 1" },
            { session = "stale-session", request_id = REPLY_REQUEST_ID, source = "return 1" },
            { session = session, request_id = REPLY_REQUEST_ID, source = string.rep("x", 8193) },
            { session = session, request_id = REPLY_REQUEST_ID, source = "return 1",
                package_name = string.rep("p", 257) },
        }
        for _, case in ipairs(cases) do
            local ok, err, replies, public_calls = SubmitDiagnostic(case.session, case.request_id, case.source,
                case.package_name)
            if not ok then
                Console.Error("[008] rejected request case raised: %s", tostring(err))
            end
            Collider.expect(ok).to.equal(true)
            Collider.expect(#replies).to.equal(0)
            Collider.expect(#public_calls).to.equal(0)
        end
    end)

    Collider.it("retains a bounded request-tagged failure when the reply transport rejects the result", function()
        local session = Middleware.GetRuntimeSession()
        ---@cast session string
        local attempts = {}
        local previous_sender = Middleware.Diagnostics.ClientReplySender
        local ok, err = xpcall(function()
            Middleware.Diagnostics.ClientReplySender = function(...)
                local call = table.pack(...)
                table.insert(attempts, call)
                if call[1] == REPLY_EVENT then
                    error("transport rejected the diagnostic reply")
                end
            end
            Middleware.Diagnostics.HandleClientLuaRequest(session, REPLY_REQUEST_ID, "return 'unreachable'")
        end, debug.traceback)
        Middleware.Diagnostics.ClientReplySender = previous_sender
        if not ok then
            Console.Error("[008] transport failure case raised: %s", tostring(err))
        end
        Collider.expect(ok).to.equal(true)
        Collider.expect(#attempts).to.equal(2)
        Collider.expect(attempts[1][1]).to.equal(REPLY_EVENT)
        Collider.expect(attempts[2][1]).to.equal("Middleware:ClientError")
        Collider.expect(attempts[2][2]).to.equal(Reliability.Reliable)

        local envelope = attempts[2][3]
        Collider.expect(Middleware.Diagnostics.ValidateClientErrorEnvelope(envelope)).to.equal(true)
        ---@cast envelope table
        local entry = envelope.entries[1]
        Collider.expect(entry.command).to.equal("client_lua_run")
        Collider.expect(entry.execution_id).to.equal(REPLY_REQUEST_ID)
        Collider.expect(envelope.sent_at_ms >= 0).to.equal(true)

        local failure = Middleware.Diagnostics.GetClientReplyFailure()
        Collider.expect(failure ~= nil).to.equal(true)
        ---@cast failure table
        Collider.expect(failure.request_id).to.equal(REPLY_REQUEST_ID)
        Collider.expect(failure.session).to.equal(session)
        Collider.expect(#failure.error > 0).to.equal(true)
        Collider.expect(#failure.error <= 512).to.equal(true)
    end)

    Collider.it("reports an unsent reply without raising when no transport is usable", function()
        local previous_sender = Middleware.Diagnostics.ClientReplySender
        local attempts = {}
        local ok, sent, failure_detail = xpcall(function()
            Middleware.Diagnostics.ClientReplySender = function(...)
                table.insert(attempts, table.pack(...))
                error("no usable transport")
            end
            return Middleware.Diagnostics.SendClientLuaResult("session-x", REPLY_REQUEST_ID, true, "value", false, nil)
        end, debug.traceback)
        Middleware.Diagnostics.ClientReplySender = previous_sender
        if not ok then
            Console.Error("[008] unusable transport case raised: %s", tostring(failure_detail))
        end
        Collider.expect(ok).to.equal(true)
        Collider.expect(sent).to.equal(false)
        Collider.expect(failure_detail == nil).to.equal(true)
        Collider.expect(#attempts).to.equal(2)
        local failure = Middleware.Diagnostics.GetClientReplyFailure()
        Collider.expect(failure ~= nil).to.equal(true)
        ---@cast failure table
        Collider.expect(failure.session).to.equal("session-x")
    end)
end)
