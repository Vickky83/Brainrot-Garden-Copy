---
name: roblox-agent-studio
description: "Connect an AI coding agent (Claude Code, Codex, Cursor, Antigravity, Copilot) to a running Roblox Studio through its built-in MCP server and use it safely: Roblox's official plugin first, one manual entry otherwise, never two; prove the connection with list_roblox_studios; open a place from the Start Page and save it; run the playtest-and-verify loop (start_stop_play, execute_luau, get_console_output); reach Roblox's Studio skills through the skill tool; work around known bugs (disconnects, the execute_luau sandbox, stale reads before multi_edit). Use whenever the user asks to 'connect to Roblox Studio', 'set up the Roblox MCP', 'let the agent see my place', 'playtest it for me', reports that Studio MCP keeps disconnecting or comes back empty, or asks which Roblox MCP server to use. Checks without Studio are roblox-agent-checks; Open Cloud is roblox-agent-cloud."
license: MIT
metadata:
  upstream: "m4bwav/roblox-agent"
---

# Roblox Studio over MCP

Outcome: the agent is connected to the right Studio window, proven by a `list_roblox_studios` result in the trace, and every change it makes in Studio is checked by a read-back or a playtest log, not by its own say-so.

## Step 1: is Studio the right tool for this job?

Pick the lowest rung that covers the job and say which one in one line:

1. Files only (`roblox-agent-checks`): scripts, modules, tests and CI. Most coding work. Studio MCP is not needed while code lives on disk under Rojo.
2. Studio MCP, read mostly: inspect the DataModel (`search_game_tree`, `inspect_instance`), read console output, take screenshots, run a playtest. This is what experienced users settle on.
3. Studio MCP, edits: instances, properties, UI, terrain and places that are not on disk. Each edit is followed by a read-back.

## Step 2: connect (only after the user says yes)

Studio must be running on Windows or macOS; there is no Linux Studio. The server is inside Studio, runs over stdio and listens on local port 13469. Since 2026-12-16 it also works from the Start Page, where the agent can open a place itself. A connected client can change every place the account can open, not only the open one, so connect only clients the user trusts.

1. To switch the server on, open a place first: the switch is in Assistant. In Studio: Assistant, then `...`, then Manage MCP Servers (newer builds: Settings, then MCP Servers), then turn on "Enable Studio as MCP server". Assistant is a button at the top right of the window, next to Collaborate, not a menu item. The setting belongs to the Roblox account and has switched itself off after Studio updates, so check it again after any update.
2. Prefer Roblox's official plugin, `Roblox/roblox-studio-agent-plugin` (MIT; Claude Code, Codex, Cowork). It registers the server for both operating systems (the entry for the other OS always shows as failed, which is expected) and adds a `roblox-get-started` skill. Claude Code: run `/plugin`, search for "Roblox Studio" and install it; `/mcp` then lists `plugin:roblox-studio:macos` and `plugin:roblox-studio:windows`. Codex: `codex plugin marketplace add Roblox/roblox-studio-agent-plugin`, then `/plugins`. The user installs it; the agent never does. If catalog search finds nothing, use item 3.
3. Without the plugin, add one entry by hand at local scope:
   - Windows: `claude mcp add --scope local Roblox_Studio -- cmd.exe /c "cd /d %LOCALAPPDATA%\Roblox && .\mcp.bat"` (the batch file must run from its own folder).
   - macOS: `claude mcp add --scope local Roblox_Studio -- /Applications/RobloxStudio.app/Contents/MacOS/StudioMCP` (or the same under `~/Applications`).
   - Other clients: Studio's Quick Connect writes the entry for Claude Code, Claude Desktop, Codex CLI, Cursor, Gemini CLI, VS Code and Antigravity.
4. Never register a second Studio server next to the plugin's: the tools appear twice and calls go to whichever loads first. Check `claude mcp list` before adding anything.
5. Verify: call `list_roblox_studios`. Its result (`{"studios":[{"id":...,"name":...}]}`, one entry per open Studio; pass that `id` as `studio_id` to the other tools) is the evidence. A client started before the entry was added does not load its tools until it restarts. A local-scope entry belongs to the exact path it was added from, drive-letter case included: a session opened as `d:` does not see an entry added under `D:`. An empty list means Studio is closed, the setting is off, or an older build has no place open. A config entry alone proves nothing.

## Step 3: working rules

- Pass `studio_id` on every call. One client can drive several Studios, and since 2026-08 every tool needs the id.
- Read before you edit. `script_read` and `script_grep` have returned stale source on large scripts. Re-read the exact lines right before a `multi_edit`, keep each edit small, and avoid anchors on aligned whitespace (padded `=` signs make `multi_edit` fail repeatedly).
- An empty `list_roblox_studios` with `401 Unauthorized` on `ws://localhost:13469/studio` in the Studio log means Studio cannot see the helper's auth token. The usual cause on Windows is a client installed as a packaged app (Claude Desktop): Windows redirects its AppData, so `auth.token` lands in the app's private folder. Fix it with the token steps in [the reference](references/troubleshooting-and-servers.md), which keep the check on. Do not set `FFlagStudioMCPProxyTokenEnforce` to false: any local program could then drive Studio.
- `execute_luau` has twice run in a capability-restricted sandbox, switched on server-side by Roblox and rolled back by staff each time (September and October 2026). While it is on: no `require` of unsandboxed ModuleScripts, `_G` nil, and creating or reparenting scripts fails with an error like "lacking capability LoadUnownedAsset ... and 3 more". Try the direct call first. If it fails with a Capabilities error, say it is Studio's sandbox coming back, not a refusal; write the script through `multi_edit` or into a synced file, and tell the user to restart Studio and check the DevForum for a staff rollback. Never suggest overriding Studio feature flags to get around it: that switches off a safety check.
- `execute_luau` returns only the first return value. Return one string built with `string.format` or `table.concat`.
- Since 2026-12-16 MCP can edit the place while a playtest runs, so fix and re-check in the same playtest. Changes in Edit stay; changes on Server or Client end with it. If an edit fails with "Edit datamodel is not available in Play mode", have the user restart Studio to get the update, or stop the playtest (`start_stop_play`), confirm with `get_studio_state`, then edit.
- Place tools (2026-12): `list_place` and `open_place` need a Studio with no place open. `close_place` returns it to the Start Page and can change the `studio_id`: call `list_roblox_studios` again. Close only a place you opened yourself. `save_place` saves a version, never publishes, and does not work during a playtest; a new place needs its first save from the user. Publish only after the user's yes (not possible in a Team Create session). When a permission is missing, use `get_permissions` and `request_permission_change`; the user approves in Studio. `screen_capture` can record video during a playtest (stills unless motion matters). `submit_feedback` sends a report to Roblox: tell the user.
- Headless Studio (`--headless`, no window, one place per process) is in Early Access since 2026-12-18. Offer it for parallel or background work only when the user's account is in the program, and read its section in [the reference](references/troubleshooting-and-servers.md) first: it saves on close and has no undo.
- There is no batch undo for agent edits. Before a multi-script change, have the user commit or save a copy of the place, or keep the change in synced files where Git can undo it.
- Search tools cap their results (`script_search` top 10, `script_grep` top 50). For a project-wide refactor, work on synced files with ripgrep instead.
- Inserting from the Creator Store (`search_asset`, `insert_asset`) can bring in backdoors. Inspect inserted scripts for `require(<number>)`, `loadstring`, `getfenv` and HTTP loaders before keeping them.
- `http_get` reaches Roblox docs domains only. Roblox's own skills come through the `skill` tool, with a place open: `rbx-debug`, `rbx-perf-profiling`, `rbx-scene-analysis`, `rbx-unit-test`, `rbx-docs-search`, `rbx-device-simulator-lua`, `rbx-instrument-analytics`, `rbx-configs-experimentation` and `rbx-create-skill`, plus `rbx-open-cloud-usage`, `rbx-permissions`, `rbx-import-asset` and `rbx-ugc-validation`. Use them for those jobs rather than improvising. `open_cloud_invoke` calls Open Cloud with no API key, within the permissions the user set (`roblox-agent-cloud`, Step 1); the place must be open and its game published. Uploads are permanent and need a folder the user approved: confirm both before any upload.

## Step 4: the playtest-and-verify loop

1. `get_studio_state`: confirm Edit mode and the right place.
2. `start_stop_play` to start. Then `execute_luau` with `datamodel_type` Server or Client to check state (a value, an instance, an attribute) and return it. In a Team Create place, newer builds list, start and join Team Tests with the same two tools (one per account).
3. `get_console_output` for errors and your own prints. `screen_capture` when the change is visual. `character_navigation` or `user_keyboard_input` to drive the player.
4. `start_stop_play` to stop. Report the returned values and log lines as the evidence.
5. Since 2026-12-16 Studio keeps full frame rate in the background while an agent works, unless it is minimized. The agent can also build a plugin, reload it and test it in one session. `capture_plugin_gui` (ids from `list_plugin_guis`) shows a plugin's window; keep Studio in front, or it returns whatever covers it.
6. The `subagent` tool (`playtest` type, beta) can run a longer test. It has reported false passes, so check its claims against console output.
7. Gameplay & playtest evidence checklist: see [verification.md](../roblox-best-practices/references/verification.md).

## Step 5: when the connection breaks

First check that Studio is running; a build from before 2026-12-16 also needs an open place. Then toggle the setting off and on and restart the client. For anything past that, read [the reference](references/troubleshooting-and-servers.md) and work through its list in order.

## Step 6: other servers

The built-in server is the default. A third-party server only for a job it cannot do, and only after the user agrees (the options are in the reference above). Never recommend an unlicensed, newly starred "Roblox MCP" repo with github.io download links (a malware lure), and never an "executor" server.

## Output

The rung chosen, the connection evidence (`list_roblox_studios` output with the `id` used as `studio_id`), and for every edit the read-back or playtest output that shows it worked.
