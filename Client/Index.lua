---🟧 Client
local current_session = nil
local pending = {}

---🟧 Client
function Middleware.GetRuntimeSession()
    return current_session
end

---🟧 Client
local function Hello()
    if Client.GetLocalPlayer() then
        Events.CallRemote("Middleware:Hello", Reliability.Reliable)
    end
end
Package.Subscribe("Load", Hello)
Client.Subscribe("SpawnLocalPlayer", Hello)
Events.SubscribeRemote("Middleware:Challenge", function(session)
    if type(session) ~= "string" then
        return
    end
    current_session = session
    Events.CallRemote("Middleware:Ready", Reliability.Reliable, session)
end)

---🟧 Client
---Send a tick from the game thread; a frozen console stops this timer too.
function Middleware.SendHeartbeat()
    if current_session and Client.GetLocalPlayer() then
        Events.CallRemote("Middleware:Heartbeat", Reliability.Unreliable, current_session)
    end
end
Timer.SetInterval(Middleware.SendHeartbeat, 2000)

---🟧 Client
---@param request_id string
---@param reply table
local function Reply(request_id, reply)
    local encoded = JSON.stringify(reply)
    if #encoded > 16384 then
        encoded = JSON.stringify({ ok = false, error = "WebUI reply exceeds transport limit" })
    end
    Events.CallRemote("Middleware:WebUIResult", Reliability.Reliable, current_session, request_id, encoded)
end

---🟧 Client
---@param ui WebUI
---@return table
local function Describe(ui)
    local size = ui:GetSize()
    return { id = ui:GetID(), name = ui:GetName(), ready = ui:IsReady(), width = size.X, height = size.Y,
        visibility = ui:GetVisibility(), frozen = ui:IsFrozen() }
end

---🟧 Client
---@param request_id string
local function Cleanup(request_id)
    local entry = pending[request_id]
    if not entry then
        return
    end
    pending[request_id] = nil
    Timer.ClearTimeout(entry.timer)
    if entry.ui:IsValid() then
        entry.ui:Unsubscribe("Middleware:JSResult", entry.callback)
    end
end

---🟧 Client
---@param ui WebUI
---@param request table
local function Evaluate(ui, request)
    local entry = { ui = ui }
    pending[request.id] = entry
    entry.callback = function(request_id, encoded)
        if request_id ~= request.id or type(encoded) ~= "string" or #encoded > 16384 then
            return
        end
        local ok, reply = pcall(JSON.parse, encoded)
        Cleanup(request.id)
        if not ok or type(reply) ~= "table" or type(reply.ok) ~= "boolean" then
            Reply(request.id, { ok = false, error = "Invalid JavaScript reply" })
        else
            -- Forward serialized JSON intact: JSON null becomes nil in Lua.
            Events.CallRemote("Middleware:WebUIResult", Reliability.Reliable, current_session, request.id, encoded)
        end
    end
    ui:Subscribe("Middleware:JSResult", entry.callback)
    entry.timer = Timer.SetTimeout(function()
        Cleanup(request.id)
        Reply(request.id, { ok = false, error = "JavaScript response timed out" })
    end, 8000)
    local expression = request.expression
    if request.action == "inspect" then
        expression = "({title:document.title,url:location.href,readyState:document.readyState,width:innerWidth,height:innerHeight,devicePixelRatio,activeElement:document.activeElement?.tagName,html:document.documentElement.outerHTML.slice(0,6000)})"
    end
    local data = JSON.stringify({ id = request.id, expression = expression })
    ui:ExecuteJavaScript([[
(async () => {
    const request = ]] .. data .. [[;
    let reply;
    try {
        const value = await (0, eval)(request.expression);
        reply = {ok: true, result: value === undefined ? null : value};
        const encoded = JSON.stringify(reply);
        if (!Object.prototype.hasOwnProperty.call(JSON.parse(encoded), "result")) throw new Error("JavaScript result is not JSON serializable");
        if (new TextEncoder().encode(encoded).length > 16000) throw new Error("JavaScript result exceeds transport limit");
        Events.Call("Middleware:JSResult", request.id, encoded);
    } catch (error) {
        Events.Call("Middleware:JSResult", request.id, JSON.stringify({ok:false,error:String(error).slice(0,2000)}));
    }
})();
]])
end

Events.SubscribeRemote("Middleware:WebUIRequest", function(session, request)
    if session ~= current_session or not Middleware.IsValidRequest(request) then
        return
    end
    local ok, err = pcall(function()
        if request.action == "list" then
            local results = {}
            for _, ui in pairs(WebUI.GetPairs()) do
                if #results >= 128 then
                    break
                end
                table.insert(results, Describe(ui))
            end
            if #results == 0 then
                Events.CallRemote("Middleware:WebUIResult", Reliability.Reliable, current_session, request.id, '{"ok":true,"result":[]}')
            else
                Reply(request.id, { ok = true, result = results })
            end
            return
        end
        local target = nil
        for _, ui in pairs(WebUI.GetPairs()) do
            if ui:GetID() == request.ui then
                target = ui
                break
            end
        end
        if not target then
            Reply(request.id, { ok = false, error = "WebUI not found" })
        elseif not target:IsReady() then
            Reply(request.id, { ok = false, error = "WebUI is not ready" })
        elseif request.action == "open-devtools" then
            target:OpenDevTools()
            Reply(request.id, { ok = true, result = Describe(target) })
        elseif request.action == "close-devtools" then
            target:CloseDevTools()
            Reply(request.id, { ok = true, result = Describe(target) })
        else
            Evaluate(target, request)
        end
    end)
    if not ok then
        Cleanup(request.id)
        Reply(request.id, { ok = false, error = tostring(err):sub(1, 2000) })
    end
end)

Package.Subscribe("Unload", function()
    local ids = {}
    for request_id in pairs(pending) do
        table.insert(ids, request_id)
    end
    for _, request_id in ipairs(ids) do
        Cleanup(request_id)
    end
end)

---🟧 Client
---@param name string
---@return string
function Middleware.ReadDownloadedBuild(name)
    if not Middleware.IsValidBuildPackage(name) then
        error("Invalid canonical build package name")
    end
    return Package.LoadFile(name .. "/Shared/ManagerBuild.lua")()
end

---🟧 Client
---Read the downloaded package markers through the Lua loader, then reply to the server.
---@param server_session string
---@param request table
function Middleware.HandleBuildRequest(server_session, request)
    if server_session ~= current_session or not Middleware.IsValidBuildChallenge(request) then
        return
    end
    local builds = {}
    for _, name in ipairs(request.packages) do
        local ok, content = pcall(Middleware.ReadDownloadedBuild, name)
        builds[name] = ok and Middleware.IsValidBuildHash(content) and content or "missing"
    end
    local encoded = JSON.stringify(builds)
    if #encoded > 16000 then
        encoded = "{}"
    end
    Events.CallRemote("Middleware:BuildResult", Reliability.Reliable, current_session, request.id, encoded)
end

Events.SubscribeRemote("Middleware:BuildRequest", Middleware.HandleBuildRequest)

Package.Require("Client/Diagnostics.lua")
