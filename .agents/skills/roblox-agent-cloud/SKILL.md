---
name: roblox-agent-cloud
description: "Use Roblox Open Cloud from an agent without Studio: run Luau headlessly on a real Roblox server (Luau Execution: create a task, poll it, read results and logs), run engine-level Jest Roblox tests that way in CI, and save or publish a place version from a built .rbxl, through one stdlib script (rbx_cloud.py) that reads the API key from the environment and prints one JSON object. Covers key scopes, limits, a dedicated test place, Saved versus Published, and the cookie-based web API limits since 2026-10-19. Use whenever the user asks to 'run Luau on Roblox servers', 'run my tests in CI against the real engine', 'Open Cloud Luau execution', 'publish my place from the command line', 'upload a place version', 'set up an Open Cloud API key', 'start a Team Test server without Studio', or a script or Luau task hits a Roblox rate limit. Local checks are roblox-agent-checks; Studio work is roblox-agent-studio."
license: MIT
metadata:
  upstream: "m4bwav/roblox-agent"
---

# Roblox Open Cloud for agents

Outcome: a Luau task ran on a Roblox server (its JSON shows `state: COMPLETE` with results and logs), or a place version was stored (its JSON shows a `versionNumber`). The API key never appears in a command line, a file the agent writes, or the transcript.

## Step 1: the key (the user's job)

Studio open and the game published? Since 2026-11 Studio's built-in MCP server has `open_cloud_invoke`, which calls Open Cloud with Studio's own auth, so no API key is needed (asset upload, badges, developer products, game passes, place settings, publishing, bans; data and memory stores go through `execute_luau`). The user sets the MCP permission level (Safe, Balanced default, Full, Custom) and approves upload folders; uploads are permanent. Fall back to a key for what cannot be granted (`universe-datastores.control:*`, `universe-datastores.objects:create`, analytics alerts) and for an endpoint that answers 401 or 403 although its scope is on. Roblox's skills `rbx-open-cloud-usage`, `rbx-permissions` and `rbx-import-asset` cover this route (`roblox-agent-studio`). Use the key below for CI, headless runs, Luau Execution and place-version uploads from a built file.

The user creates an API key at the Creator Dashboard (Open Cloud, API Keys), limited to the one experience and to these permissions:

- Luau Execution: `universe.place.luau-execution-session` write and read.
- Uploading place versions: `universe-places` write.

They put it in the environment as `ROBLOX_API_KEY` (or another variable named with `--key-env`). On Windows: `setx ROBLOX_API_KEY "<key>"` then a new shell; on macOS and Linux: `export ROBLOX_API_KEY=...` in their shell profile. In CI it is a repository secret. Never ask for the key in chat, never write it to a file, and never pass it as an argument. Keep a dedicated test place in the experience, so engine tests never run against the live place. A key that nobody used or edited for 60 days expires by itself; the user revives it by switching Enable Key off and on.

## Step 2: run Luau on a Roblox server

```bash
python3 .agents/skills/roblox-agent-cloud/scripts/rbx_cloud.py run --universe <id> --place <id> [--version <n>] --script task.luau [--timeout 300]
```

- The script's `return` values come back in `results`, and `print` and `warn` output comes back in `logs` (last 200 lines). Exit 0 when the task completed, 1 when it failed or the API refused (the JSON holds the HTTP code and Roblox's message), 2 for a usage error.
- `--dry-run` prints the request without sending it and needs no key. Use it to show the user what will run.
- Limits (docs, 2026-12-18): a task runs at most 5 minutes; 10 tasks at once per place; 5 task creations a minute per key owner; script and results up to 4 MB each; logs keep 450 KB; task data is kept 24 hours.
- An hourly limit exists too, missing from the docs. The refusal is HTTP 429 `RESOURCE_EXHAUSTED`, and `response.retry_after` is the wait in seconds, up to an hour: tell the user and wait. It counts per account, so another key, place or universe does not help. Put all checks of one run into one task.
- The engine can be newer than the players' one (follows the release channel of the key owner's account). Return `version()` when that matters.
- The task runs with the full engine API against the place version given, or the latest. Changes are lost unless the script calls `SavePlaceAsync`, and it should not do that without the user's yes.

## Step 3: engine tests in CI (Jest Roblox)

1. Build a test place that includes the tests, a `jest.config` module in the test root, and Jest Roblox (`roblox/jest` and `roblox/jest-globals` from Wally; the older `jsdotlua/jest` name stops at 3.10). Set `ServerScriptService.LoadStringEnabled` in the project (`"ServerScriptService": { "$properties": { "LoadStringEnabled": true } }`): Jest loads specs with `loadstring`, and without it every suite fails with "loadstring() is not available". Then `rojo build test.project.json -o test.rbxl`.
2. Store it as a new version of the test place: `rbx_cloud.py publish --universe <id> --place <test place> --file test.rbxl` (Saved by default). Note the `versionNumber`.
3. Run the test entry script against that version: `rbx_cloud.py run ... --version <n> --script references/run-jest.luau`. It returns the pass and fail counts, and a failing test makes the task fail.
4. Treat the counts in `results` as the evidence. A completed task with zero tests found is a failure of the setup, not a pass.

[references/run-jest.luau](references/run-jest.luau) is the entry script, adapted from Jest Roblox's README; edit the paths to where the project puts Jest and its tests. For a fuller runner, `christopher-buss/jest-roblox-cli` (npm `@isentinel/jest-roblox`) and Roblox's `rocale-cli` do the same over Open Cloud. Point the user at one of them for a large suite.

## Step 4: save or publish a place version

```bash
python3 .agents/skills/roblox-agent-cloud/scripts/rbx_cloud.py publish --universe <id> --place <id> --file build.rbxl [--type Saved|Published] [--yes]
```

- `Saved` stores a version and players do not see it. `Published` makes it live, so the script refuses it without `--yes`, and the agent passes `--yes` only after the user says so in this conversation.
- HTTP 409 "Server is busy and unable to process your upload request" can happen while Studio has the place open; ask the user to close the place in Studio before retrying.
- The script sends `POST /universes/v1/{universeId}/places/{placeId}/versions`. Roblox's guide moved to the Assets API in 2026-11. If the script's endpoint stops answering, or before you run `rojo upload` (it publishes live by default), read [the reference](references/other-open-cloud.md).
- Neither route updates `EditableImage`, `EditableMesh`, `PartOperation`, `SurfaceAppearance` or `BaseWrap` instances: publish those from Studio.

## Step 5: other Open Cloud work

- Look an endpoint up before calling it, never from memory. Start at the index `https://create.roblox.com/docs/cloud/llms.txt` and open the one feature page you need. More than half are marked EXPERIMENTAL: tell the user when you use one. To search the `openapi.json` or see recent changes, read [the reference](references/other-open-cloud.md).
- Several checks in a row against one live server, without Studio: the Game Server API (beta since 2026-12-17). It starts a Team Test server or joins the Team Create session, where scripts edit the place. Read its section in the reference first. For one task, use Step 2.
- Cookie-authenticated and unauthenticated web APIs (badges, datastores, game-persistence, inventory, thumbnails, users) have much lower rate limits since 2026-10-19, often around 100 a minute. Open Cloud limits are unchanged, so move scripts to an API key or OAuth 2.0.
- Data stores: in-game and Open Cloud calls now share one per-experience budget (since 2026-07-29), so a bulk Open Cloud job can starve live servers. Run it off-peak and say so.
- `CreateAssetAsync`, `CreateAssetVersionAsync` and `AssetService:CreatePlatformContentAsync` work in Luau Execution tasks (full release 2026-12-16); uploads are permanent, so ask first.

## Output

The command run (key never shown), the JSON's `state` or `versionNumber`, the results or test counts, and any log lines that matter.
