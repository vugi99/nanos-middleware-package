# Workarounds

- Hex-encode JSON console requests to avoid dependence on engine console quoting or shell escaping.
- ExecuteJavaScript has no synchronous result; a temporary per-instance event subscription returns a correlated serialized reply with an eight-second deadline. Unsubscribe when done or unloading.
- Forward serialized JSON through Lua intact so JavaScript null values are preserved; Lua JSON parsing represents them as nil.
- Native screenshots walk descendants of middleware-tracked launcher PIDs because Unreal render and CEF windows belong to the shipping child process.
