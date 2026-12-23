# Studio MCP: broken connections and other servers

Loaded on demand by [SKILL.md](../SKILL.md) (Step 5 and Step 6). Sources are in [RESEARCH.md](../RESEARCH.md).

## When the connection breaks

Check in this order:

1. Is Studio open? Since 2026-12-16 the Start Page is enough. A build from before that also needs an open place: until then the server reports 0 tools and `list_roblox_studios` comes back empty (L-001).
2. Is the setting still on? Toggle it off and on. That is the only fix for drops every 5 to 15 minutes.
3. Restart the client so it relaunches the server.
4. A place opened before Assistant finished loading may never connect. Reopen the place.
5. An outdated Studio lacks `mcp.bat` or `StudioMCP`. On Windows, `mcp.bat` appears only once the setting has been enabled; the binary itself is `StudioMCP.exe` in the Studio version folder under `%LOCALAPPDATA%\Roblox\Versions`.
6. On Windows, a Roblox folder path with spaces broke `mcp.bat` in 2026-09. Roblox staff also ask whether the Windows username has spaces or non-Latin characters when a client never connects.
7. Port 13469 may be taken by another program.
8. If a client update broke the handshake (Claude Code 2.1.281, 2026-09-25), setting `MCP_PROTOCOL_NEGOTIATION=legacy` in that client's environment was the workaround until Roblox's fix on 2026-09-27.

9. `401 Unauthorized` in the Studio log and an empty Studio list (since 2026-10-27, DevForum 4960526, steps from Roblox staff):
   - List every copy of the token: `Get-ChildItem -Path $env:LOCALAPPDATA -Filter "auth.token" -Recurse -File -Force -ErrorAction SilentlyContinue`. A copy under `Packages\Claude_...\LocalCache\Local\Roblox\StudioMCP` and none in `%LOCALAPPDATA%\Roblox\StudioMCP` is the packaged-app case.
   - With the user's yes: quit the AI clients, end every `StudioMCP.exe`, copy that same `auth.token` to `%LOCALAPPDATA%\Roblox\StudioMCP\auth.token` and to the other places the command listed, remove any `FFlagStudioMCPProxyTokenEnforce: false` override from `ClientAppSettings.json` or Studio's own Flag Editor (off by default, in Studio Settings since 2026-12-16), then start the client, then Studio. The token is a credential: never print its contents.
   - Staff said on 2026-11-02 that a fix is coming. No fix had been posted in that thread by 2026-12-22.

## Bugs reported in December 2026

Read on 2026-12-22, every reply included; the numbers are DevForum threads. Roblox staff say these are fixed. If one still shows up, have the user restart Studio so that it loads the update, then read the thread again:

- "Full access" made every `open_cloud_invoke` call fail with `x-api-key has a value too long`: patched 2026-12-18 (5038110). One user still had it on 2026-12-20, and lost custom permissions at every Studio restart. Balanced works.
- Group uploads failed with 403 although `asset:write` was allowed: fixed 2026-12-18 (5038104). `asset:read` and `asset:write` were missing from MCP Permissions: fixed the same day (5037321).
- "Edit datamodel is not available in Play mode": the update finished rolling out on 2026-12-17 (5036156).
- `execute_luau` crashed Studio on thousands of nested parentheses: since 2026-12-10 it returns an error instead (5010839).

Still open:

- `get_permissions` returns an empty `upload_directories` although folders were added under Local file access (5040645, no staff answer). The list is not proof: two users could upload anyway. Try one upload with the file's full path before you tell the user that access is missing.

## Headless Studio (Early Access, 2026-12-18)

Studio without a window, for agents over MCP (DevForum 5038555). Windows and macOS only. The user applies to the program, accepts it under Early Access Programs in their Roblox account settings and restarts Studio. It needs build 0.752.400.7521754 or later from the `ZHeadlessDaemon` channel, and the user must have signed in through desktop Studio. An agent cannot do any of that for them. Expect tools to change between builds.

- Launch in the background: `RobloxStudioBeta.exe --headless`, with `-localPlaceFile <full path>` or `-placeId <id>` to open a place. Send the output to a log file. A wrong path opens an empty place without an error, so check the file first.
- `list_roblox_studios` shows it with `headless: true`. Wait for `mode: Edit`. `open_place` returns a new `studio_id`.
- Work on a copy. `close_place` saves the place unless told to discard, `ChangeHistoryService` is off so nothing can be undone, and killing the process loses unsaved edits. A change that sets only attributes is not saved.
- One place per process; start another for a second place. The same file cannot be open in desktop Studio at the same time.
- The picture is always 1920 x 1080. Recordings stop at 30 seconds and work only during a playtest. TeleportService, StudioTestService and the device emulator do not work, plugins are not loaded, and a user reports that Script Sync does not run.
- It does not look like desktop Studio: users saw no bloom, no ambient occlusion and jagged edges, and staff are looking into it (2026-12-21). Judge how a place looks in desktop Studio.
- A playtest closes headless Studio, and the MCP call hangs, when `Workspace.NextGenerationReplication` is Enabled. Staff reproduced it on 2026-12-21 and will fix it. Until then playtest such a place in desktop Studio.
- Finish with `save_place`, then `close_place`. A process that was started with a place then exits by itself. Stop one that was started without a place by its process id.
- Wait 30 seconds before you reopen a Team Create place, or it can load the previous version.

## Other servers

The built-in server is the default.

- `Chrrxs/robloxstudio-mcp` (MIT, npm `@chrrxs/robloxstudio-mcp`, the maintained fork of the archived boshyxd server) adds multi-client playtests, runtime eval, breakpoints and profilers. Use it only for a job the built-in server cannot do, and only after the user agrees, because Roblox's plugin advises against third-party servers.
- `Roblox/studio-rust-mcp-server` is archived (2026-04-03).
- Never recommend a "Roblox MCP" repo that has no license, appeared recently with a cluster of near-identical star counts, or links "Download" buttons to github.io pages: that pattern is a malware lure.
- Never use "executor" MCP servers, which drive exploit clients in live games against Roblox's terms.
