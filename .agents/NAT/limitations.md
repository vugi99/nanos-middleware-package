# Limitations

- Native screenshots currently support Windows clients directly or through WSL, using Windows Python. Linux desktop clients are not covered.
- Light clients run CEF but have no game render window; automatic WebUI sizes can collapse to 1–2 pixels. Use a full client to verify layout, scaling, input focus and visual output.
- Direct CEF remote debugging listeners were unavailable in live flag probes. Inspection uses the Nanos WebUI bridge; screenshots capture native windows.
- PrintWindow requires an unminimized, responsive target and can return stale/blank content for unsupported surfaces. Inspect the output image to confirm its contents.
- DOM inspection truncates HTML and does not provide complete network/debugger profiling data. Eval returns JSON values, not object handles.

## Local-file origin warning

On Windows client 1.157.1 / CEF Chromium 151, the retained `spike-agent-observation` WebUI showed an access-denied local-file warning for its own Index.html in native DevTools. The initial request/initiator remains unidentified. The full screenshot and computed stylesheet color confirmed that the page rendered; its classic JavaScript click handler and middleware event bridge still worked. Separate fetches of the same HTML and Index.css returned `TypeError: Failed to fetch`.

This is a resource-access restriction, not sufficient evidence of total page-load failure. Use the existing DOM and event bridge for inspection/data transfer. A general security-disable flag is not required for middleware tools. See [Chromium loader source](https://chromium.googlesource.com/chromium/src/+/main/third_party/blink/renderer/core/loader/base_fetch_context.cc) and NAT WebUI rules.

The documented lowercase `file://UI/index.html` path reproduces the warning after native DevTools opens; the inline about:blank/LoadHTML control does not. The absolute URL in the message is the resolved client-cache URL. See the retained canonical-path probe report. The engine additionally blocks ExecuteJavaScript on pages it treats as non-local; inline about:blank control inspection returned that explicit engine error. Listing and native inspector access remain available.
