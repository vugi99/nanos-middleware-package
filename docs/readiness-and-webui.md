# Readiness, Requests, and WebUI

A session challenge/acknowledgment produces `[middleware] Player ready: <name> (ID: <id>)`. Package reload resets readiness and creates a new session; wait again before sending client work. Readiness confirms package code and a local player, while each WebUI has its own ready state.

`middleware_webui <hex-json>` is the server console transport for the Python CLI. Requests select one player and UI and use unique IDs; replies must match the player, request and package session. JavaScript expressions await promises, return JSON values, and report serialization errors explicitly. Expression limit: 8192 UTF-8 bytes, console payload: 9000 decoded bytes, reply: 16384 UTF-8 bytes. Client JavaScript requests expire after 8 seconds and server requests after 10 seconds; CLI defaults to 15 seconds. DOM inspection returns at most 6000 HTML characters; listings return at most 128 instances.

JavaScript inspection/evaluation is restricted to pages the engine considers local. Listing and native DevTools access remain available for other pages; the CLI reports the engine error when evaluation is disallowed.
