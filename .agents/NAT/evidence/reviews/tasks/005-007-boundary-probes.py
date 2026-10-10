from pathlib import Path
source_path = Path('/home/alexa/nanos/paserver/Packages/middleware/scripts/check_diagnostics.py')
source = source_path.read_text().replace('Subscribe=function() end,', 'Subscribe=function(_, fn) LogHandler=fn end,', 1)
injection = '''
    if side == "Server":
        lua.execute("""
            local function Entry(text)
                return {text=text,severity='Error',captured_at_ms=1,sequence=1,
                    origin='runtime',expected=false,truncated=false}
            end
            local env={version=1,sent_at_ms=1,entries={}}
            for i=1,5 do env.entries[i]=Entry(string.rep('x',2000)) end
            print('aggregate 10000-byte envelope accepted:', Middleware.Diagnostics.ValidateClientErrorEnvelope(env))
            env.entries={Entry('x')}; env.sent_at_ms=math.huge
            env.entries[1].captured_at_ms=math.huge; env.entries[1].sequence=math.huge
            env.entries[1].truncated={unexpected=true}; env.unknown={nested=true}
            print('infinity/nonboolean/unknown envelope fields accepted:', Middleware.Diagnostics.ValidateClientErrorEnvelope(env))
            local plain=Middleware.Diagnostics.FormatClientError('Player (ID: 1)',Entry('plain'),1,2)
            print('unknown context explicitly shown:', plain:find('unknown',1,true) ~= nil)
            local old=Package.LoadFile
            Package.LoadFile=function() error('original loader failure with trace') end
            local ok,err,code=Middleware.Diagnostics.EvalSnippet("Package.LoadFile('bad.lua')",'lua_run')
            print('required load error code:',code,'original traceback retained:',err:find('stack traceback',1,true) ~= nil)
            Package.LoadFile=old
        """)
    else:
        lua.execute("""
            Client.GetLocalPlayer=function() return {} end
            Client.GetTime=function() return 20000 end
            Middleware.Diagnostics.ClearClientErrorBuffer()
            Middleware.Diagnostics.QueueClientErrorEntry(Middleware.Diagnostics.CreateClientErrorEntry(string.rep('x',2000),LogType.Error))
            Middleware.Diagnostics.QueueClientErrorEntry(Middleware.Diagnostics.CreateClientErrorEntry('second genuine failure',LogType.Error))
            Middleware.Diagnostics.FlushErrorBuffer()
            local envelope=LastRemote[3]
            print('flushed entry lengths:',#envelope.entries[1].text,#envelope.entries[2].text)
            print('own flushed envelope accepted:',Middleware.Diagnostics.ValidateClientErrorEnvelope(envelope))
            print('queue remaining after rejected envelope:',#Middleware.Diagnostics.GetClientErrorBuffer())
            Middleware.Diagnostics.ClearClientErrorBuffer()
            Middleware.Diagnostics.WithExpectedError({scope_id='owned-test'},function()
                LogHandler('unrelated native failure',LogType.Error)
            end)
            local entry=Middleware.Diagnostics.GetClientErrorBuffer()[1]
            print('unrelated native failure marked expected:',entry.expected,entry.scope_id)
        """)
'''
source = source.replace('    print(f"{side}:', injection + '    print(f"{side}:')
exec(compile(source, str(source_path), 'exec'), {'__file__':str(source_path),'__name__':'__main__'})
