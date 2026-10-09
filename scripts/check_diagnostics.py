"""Exercise Lua diagnostics in Lua 5.4 without starting game processes (requires lupa)."""

import json
from pathlib import Path

from lupa.lua54 import LuaRuntime, lua_type

ROOT = Path(__file__).resolve().parents[1]


def check(side):
    lua = LuaRuntime(unpack_returned_tuples=True)
    captured = []

    def primitive(value):
        if lua_type(value) == "table":
            return {str(key): primitive(child) for key, child in value.items()}
        return value

    lua.globals().Serialize = lambda value: json.dumps(primitive(value))
    lua.globals().Capture = captured.append
    lua.execute('''
        Middleware = {}
        Console = {RegisterCommand=function() end, Subscribe=function() end,
            Unsubscribe=function() end}
        function Console.Log(...) Capture(string.format(...)) end
        Console.Error = Console.Log
        Console.Warn = Console.Log
        JSON = {stringify=function(value) return Serialize(value) end}
        NanosTable = {Dump=function(value) return Serialize(value) end}
        Events = {SubscribeRemote=function() end, CallRemote=function(...) LastRemote=table.pack(...) end}
        Timer = {SetTimeout=function(fn) return fn end, ClearTimeout=function() end, SetInterval=function() end}
        Player = {Subscribe=function() end, GetPairs=function() return {} end}
        Character = {GetPairs=function() return {} end}
        Prop = {GetPairs=function() return {} end}
        WebUI = {GetPairs=function() return {} end}
        Server = {GetTime=function() return 1000 end}
        Client = {GetTime=function() return 1000 end, GetLocalPlayer=function() return nil end}
        Reliability = {Reliable=1}
        PackageType = {Script=1, GameMode=2, LoadingScreen=4, Map=16, CModule=32}
        LogType = {Error=1, Fatal=2, Warning=3, Display=4, Log=5, Debug=6, ScriptingError=7, Verbose=8}
        Package = {Require=function() end, Subscribe=function() end, Export=function() end}
        TestCount = 0
        Collider = {describe=function(_, fn) fn() end,
            it=function(name, fn) local ok, err=xpcall(fn, debug.traceback)
                assert(ok, name .. ': ' .. tostring(err)); TestCount=TestCount+1 end,
            expect=function(actual) return {to={equal=function(expected)
                assert(actual == expected, tostring(actual) .. ' ~= ' .. tostring(expected)) end}} end}
    ''')
    lua.execute((ROOT / "Shared/Index.lua").read_text(), name="Shared/Index.lua")
    for file in ("Shared/Diagnostics.lua", "Shared/Commands.lua", f"{side}/Diagnostics.lua", f"{side}/Commands.lua"):
        lua.execute((ROOT / file).read_text(), name=file)
    if side == "Server":
        lua.execute((ROOT / "Server/Index.lua").read_text(), name="Server/Index.lua")
    for file in sorted((ROOT / side / "Tests").glob("*.lua")):
        lua.execute(file.read_text(), name=str(file))
    if side == "Server":
        lua.execute('''
            local unicode, truncated = Middleware.Diagnostics.BoundedText('éé', 3)
            assert(unicode == 'é' and truncated and utf8.len(unicode) == 1)
            local binary = Middleware.Diagnostics.BoundedText('ok' .. string.char(255), 8)
            assert(binary == 'ok')
            local report = Middleware.Diagnostics.RunCommand("lua_run", {"error('broken')"}, string.rep('1',32))
            assert(report.Completed and report.Failed)
            report = Middleware.Diagnostics.RunCommand("lua_run", {"return string.rep('z',6000)"}, string.rep('2',32))
            assert(report.Completed and not report.Failed and report.Truncated)
            local first = {GetID=function() return 1 end}
            local second = {GetID=function() return 2 end}
            local outsider = {GetID=function() return 3 end}
            Player.GetPairs=function() return {first,second} end
            Middleware.IsPlayerReady=function() return true end
            Middleware.GetRuntimeSession=function() return 'fresh' end
            report = Middleware.Diagnostics.RunCommand("client_lua_run", {"all","return 42"}, string.rep('3',32))
            assert(report.Pending and not report.Completed and report.Remaining == 2)
            Middleware.Diagnostics.HandleClientLuaResult(first,'stale',report.ID,true,'42')
            Middleware.Diagnostics.HandleClientLuaResult(outsider,'fresh',report.ID,true,'42')
            assert(report.Remaining == 2)
            Middleware.Diagnostics.HandleClientLuaResult(first,'fresh',report.ID,true,'42')
            Middleware.Diagnostics.HandleClientLuaResult(first,'fresh',report.ID,true,'42')
            assert(report.Remaining == 1 and not report.Completed)
            Middleware.Diagnostics.HandleClientLuaResult(second,'fresh',report.ID,false,'error',false,'LUA_COMPILE_ERROR')
            assert(report.Completed and report.Failed and #report.Replies == 2)
            assert(report.ErrorCode == "LUA_COMPILE_ERROR" and report.Replies[2].code == "LUA_COMPILE_ERROR")
            report = Middleware.Diagnostics.RunCommand("client_lua_run", {"all","return 42"}, string.rep('4',32))
            Middleware.Diagnostics.ExpireCommand(report.ID, report)
            assert(report.Completed and report.Failed)
        ''')
        for nonce in "1234":
            terminal = [line for line in captured if line.startswith("COMMAND_END " + nonce * 32 + " ")]
            assert len(terminal) == 1, (nonce, terminal)
        lua.execute('''
            Middleware.DecodeRequest=function() return {id=string.rep('e',32),command='lua_run',args={"Counter=(Counter or 0)+1"}} end
            Middleware.Diagnostics.HandleCommandRequest('encoded')
            Middleware.Diagnostics.HandleCommandRequest('encoded')
            assert(Counter == 1)
        ''')
    print(f"{side}: {lua.globals().TestCount} existing diagnostic cases passed")


if __name__ == "__main__":
    check("Server")
    check("Client")
    print("Command failure, truncation, request replay, cohort, stale/duplicate replies and timeout passed")
