---🟦 Server
---Builds one pending client diagnostic report owned by a single player.
---@param request_id string
---@param player table
---@return table report
local function NewPendingClientLuaReport(request_id, player)
    return {
        ID = request_id,
        Command = "client_lua_run",
        Pending = true,
        Failed = false,
        Output = {},
        Bytes = 0,
        Replies = {},
        Players = { [player] = true },
        Remaining = 1,
    }
end

---🟦 Server
---Calls the reply acceptor with intentionally malformed payload values so the
---negative cases stay explicit without fighting the published parameter types.
---@param report table|nil
---@param player table
---@param client_session any
---@param request_id any
---@param reply_success any
---@param reply_result any
---@return boolean accepted
local function AcceptMalformedReply(report, player, client_session, request_id, reply_success, reply_result)
    return Middleware.Diagnostics.AcceptClientLuaReply(report, player, client_session, request_id,
        reply_success, reply_result, false, nil)
end

---🟦 Server
Collider.describe("Middleware correlated client replies", function()
    Collider.it("completes a correlated reply and rejects stale, foreign and duplicate replies", function()
        local request_id = string.rep("d", 32)
        local player = { GetID = function() return 7 end }
        local report = NewPendingClientLuaReport(request_id, player)

        Collider.expect(Middleware.Diagnostics.AcceptClientLuaReply(report, player, "stale-session", request_id,
            true, "ignored", false, nil)).to.equal(false)
        Collider.expect(report.Remaining).to.equal(1)

        local foreign = { GetID = function() return 8 end }
        Collider.expect(Middleware.Diagnostics.AcceptClientLuaReply(report, foreign, Middleware.GetRuntimeSession(),
            request_id, true, "ignored", false, nil)).to.equal(false)
        Collider.expect(report.Remaining).to.equal(1)

        Collider.expect(Middleware.Diagnostics.AcceptClientLuaReply(report, player, Middleware.GetRuntimeSession(),
            request_id, true, "reply-one", false, nil)).to.equal(true)
        Collider.expect(report.Completed).to.equal(true)
        Collider.expect(report.Failed).to.equal(false)
        Collider.expect(#report.Replies).to.equal(1)
        Collider.expect(report.Replies[1].player).to.equal(7)
        Collider.expect(report.Replies[1].ok).to.equal(true)
        Collider.expect(report.Replies[1].output).to.equal("reply-one")
        Collider.expect(report.Replies[1].code).to.equal(nil)

        Collider.expect(Middleware.Diagnostics.AcceptClientLuaReply(report, player, Middleware.GetRuntimeSession(),
            request_id, true, "duplicate", false, nil)).to.equal(false)
        Collider.expect(#report.Replies).to.equal(1)
    end)

    Collider.it("maps failure codes and bounds the recorded output", function()
        local request_id = string.rep("e", 32)
        local player = { GetID = function() return 3 end }
        local report = NewPendingClientLuaReport(request_id, player)
        Collider.expect(Middleware.Diagnostics.AcceptClientLuaReply(report, player, Middleware.GetRuntimeSession(),
            request_id, false, string.rep("z", 600), true, "LUA_COMPILE_ERROR")).to.equal(true)
        Collider.expect(report.Completed).to.equal(true)
        Collider.expect(report.Failed).to.equal(true)
        Collider.expect(report.ErrorCode).to.equal("LUA_COMPILE_ERROR")
        Collider.expect(report.Truncated).to.equal(true)
        Collider.expect(#report.Replies[1].output).to.equal(512)
        Collider.expect(report.Replies[1].code).to.equal("LUA_COMPILE_ERROR")
        Collider.expect(report.Error).to.equal(report.Replies[1].output)

        local runtime_id = string.rep("f", 32)
        local runtime_report = NewPendingClientLuaReport(runtime_id, player)
        Collider.expect(Middleware.Diagnostics.AcceptClientLuaReply(runtime_report, player,
            Middleware.GetRuntimeSession(), runtime_id, false, "Runtime Error: boom", false, "UNKNOWN_CODE")).to.equal(true)
        Collider.expect(runtime_report.ErrorCode).to.equal("LUA_RUNTIME_ERROR")
        Collider.expect(runtime_report.Replies[1].code).to.equal("LUA_RUNTIME_ERROR")
    end)

    Collider.it("rejects unbounded and malformed reply payloads", function()
        local request_id = string.rep("b", 32)
        local player = { GetID = function() return 4 end }
        local report = NewPendingClientLuaReport(request_id, player)
        local session = Middleware.GetRuntimeSession()

        Collider.expect(Middleware.Diagnostics.AcceptClientLuaReply(report, player, session, request_id,
            true, string.rep("z", 8193), false, nil)).to.equal(false)
        Collider.expect(AcceptMalformedReply(report, player, session, request_id, "yes", "x")).to.equal(false)
        Collider.expect(AcceptMalformedReply(report, player, session, request_id, true, 42)).to.equal(false)
        Collider.expect(AcceptMalformedReply(report, player, session, 7, true, "x")).to.equal(false)
        Collider.expect(Middleware.Diagnostics.AcceptClientLuaReply(nil, player, session, request_id,
            true, "x", false, nil)).to.equal(false)
        Collider.expect(report.Remaining).to.equal(1)
        Collider.expect(report.Completed == nil).to.equal(true)
    end)
end)

---🟦 Server
Collider.describe("Middleware correlated evaluation failures", function()
    Collider.it("distinguishes compile and runtime failures and restores report scope", function()
        local invalid = Middleware.Diagnostics.RunCommand("lua_run", { "return )" }, string.rep("a", 32))
        Collider.expect(invalid.Completed).to.equal(true)
        Collider.expect(invalid.Failed).to.equal(true)
        Collider.expect(invalid.ErrorCode).to.equal("LUA_COMPILE_ERROR")
        Collider.expect(invalid.Error:find("Syntax Error", 1, true) ~= nil).to.equal(true)
        local crashed = Middleware.Diagnostics.RunCommand("lua_run", { "error('owned failure')" }, string.rep("b", 32))
        Collider.expect(crashed.Completed).to.equal(true)
        Collider.expect(crashed.Failed).to.equal(true)
        Collider.expect(crashed.ErrorCode).to.equal("LUA_RUNTIME_ERROR")
        local valid = Middleware.Diagnostics.RunCommand("lua_run", { "return 7" }, string.rep("c", 32))
        Collider.expect(valid.Completed).to.equal(true)
        Collider.expect(valid.Failed).to.equal(false)
        Collider.expect(Middleware.Diagnostics.GetCommandReport() == nil).to.equal(true)
    end)
end)
