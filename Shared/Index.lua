---🟨 Shared
---@class Middleware
Middleware = {}
Package.Export("Middleware", Middleware)

---🟨 Shared
---Decode console data without evaluating Lua or depending on shell quoting.
---@param encoded string
---@return table|nil
function Middleware.DecodeRequest(encoded)
    if type(encoded) ~= "string" or #encoded > 18000 or #encoded % 2 ~= 0 or encoded:find("[^a-f0-9]") then
        return nil
    end
    local decoded = encoded:gsub("..", function(pair)
        return string.char(tonumber(pair, 16))
    end)
    local ok, request = pcall(JSON.parse, decoded)
    if not ok or type(request) ~= "table" then
        return nil
    end
    return request
end

---🟨 Shared
---@param request table
---@return boolean
function Middleware.IsValidRequest(request)
    if type(request) ~= "table" or type(request.id) ~= "string" or #request.id ~= 32 or request.id:find("[^a-f0-9]") then
        return false
    end
    local actions = { list = true, inspect = true, eval = true, ["open-devtools"] = true, ["close-devtools"] = true }
    if not actions[request.action] then
        return false
    end
    if type(request.player) ~= "number" or request.player % 1 ~= 0 or request.player < 1 or request.player > 4294967295 then
        return false
    end
    if request.action ~= "list" and (type(request.ui) ~= "number" or request.ui % 1 ~= 0 or request.ui < 0 or request.ui > 4294967295) then
        return false
    end
    return type(request.expression) == "string" and #request.expression <= 8192
end

---🟨 Shared
---@param last_time number|nil
---@param now number
---@return boolean
function Middleware.ShouldChallenge(last_time, now)
    return last_time == nil or now - last_time >= 500
end

---🟨 Shared
---@param expected string
---@param received any
---@param already_ready boolean|nil
---@return boolean
function Middleware.ShouldMarkReady(expected, received, already_ready)
    return expected == received and not already_ready
end

---🟨 Shared
---@param request table
---@return boolean
function Middleware.IsValidBuildRequest(request)
    if type(request) ~= "table" or type(request.id) ~= "string" or #request.id ~= 32 or request.id:find("[^a-f0-9]") then
        return false
    end
    if type(request.builds) ~= "table" then
        return false
    end
    if request.players ~= nil then
        if type(request.players) ~= "table" or #request.players < 1 or #request.players > 16 then
            return false
        end
        local seen = {}
        for index, player_id in pairs(request.players) do
            if type(index) ~= "number" or index % 1 ~= 0 or index < 1 or index > #request.players
                or type(player_id) ~= "number" or player_id % 1 ~= 0 or player_id < 1 or player_id > 4294967295 or seen[player_id] then
                return false
            end
            seen[player_id] = true
        end
    end
    local count = 0
    for name, content in pairs(request.builds) do
        count = count + 1
        if count > 64 or type(name) ~= "string" or #name > 128 or not name:match("^[%w_-]+$") then
            return false
        end
        if type(content) ~= "string" or #content ~= 64 or content:find("[^a-f0-9]") then
            return false
        end
    end
    return count > 0
end

---🟨 Shared
---@param name any
---@return boolean
function Middleware.IsValidBuildPackage(name)
    return type(name) == "string" and #name > 0 and #name <= 128 and name:match("^[%w_-]+$") ~= nil
end

---🟨 Shared
---@param content any
---@return boolean
function Middleware.IsValidBuildHash(content)
    return type(content) == "string" and #content == 64 and content:find("[^a-f0-9]") == nil
end

---🟨 Shared
---@param request any
---@return boolean
function Middleware.IsValidBuildChallenge(request)
    if type(request) ~= "table" or type(request.id) ~= "string" or #request.id ~= 32 or request.id:find("[^a-f0-9]")
        or request.builds ~= nil or type(request.packages) ~= "table" or #request.packages < 1 or #request.packages > 64 then
        return false
    end
    local seen = {}
    for index, name in pairs(request.packages) do
        if type(index) ~= "number" or index % 1 ~= 0 or index < 1 or index > #request.packages
            or not Middleware.IsValidBuildPackage(name) or seen[name] then
            return false
        end
        seen[name] = true
    end
    return true
end

Package.Require("Shared/Diagnostics.lua")
Package.Require("Shared/Commands.lua")
