# Open Cloud beyond the script

Loaded on demand by [SKILL.md](../SKILL.md) (Step 4 and Step 5). Sources are in [RESEARCH.md](../RESEARCH.md). Checked on 2026-12-22.

## Find an endpoint

1. Open the index, `https://create.roblox.com/docs/cloud/llms.txt` (about 20 KB), and pick the feature.
2. Open that one page, `https://create.roblox.com/docs/cloud/reference/features/<feature>.md`. It lists each path with its scopes, limits and an example. `<feature>/updates.md` next to it lists the recent changes.
3. For a search by path, download `https://create.roblox.com/docs/cloud/openapi.json` to a temporary folder and filter it with a script. It is 6 MB, so never read it whole. Each operation has `x-roblox-stability`, `x-roblox-scopes` and `x-roblox-rate-limits`.

Of 1,251 operations, 700 were EXPERIMENTAL, 168 BETA and 65 STABLE; 318 had no label. An experimental one can change without notice: tell the user, and check the path again before each job. The instances (Engine) API, which edits scripts over Open Cloud, is BETA.

Open Cloud added more than 350 endpoints since October (accounts, groups, localization, matchmaking, Studio, Team Create and more). Before you say that one does not exist, look at the weekly change pages, named after the Monday: `https://create.roblox.com/docs/cloud/updates/2026-12-14.md`.

## Upload a place through the Assets API

Roblox's guide for place publishing uses this route since November 2026. `rbx_cloud.py publish` still sends the older place-version request, which the reference keeps without a deprecation note. Follow the guide when that request stops working: `https://create.roblox.com/docs/cloud/guides/usage-place-publishing.md`.

- Send `PATCH https://apis.roblox.com/assets/v1/assets/{placeId}` as a multipart form: `request` holds `{"assetId": "<placeId>", "assetType": "Place", "published": false}`, `fileContent` holds the file.
- The answer is an operation. Poll `GET /assets/v1/operations/{operationId}` until `done` is true. `response.revisionId` is the version number and `isPublished` says whether it is live.
- Saving needs the scope `universe-places:write`. `"published": true` makes it live and needs `universe:publish`, which only a key owned by a user can hold, not a group's key. The rule of Step 4 applies: publish only after the user said so.
- The same instance types are left out: EditableImage, EditableMesh, PartOperation, SurfaceAppearance and BaseWrap.

`rojo upload` uses this route since 7.8.0. Three things about it surprise people: it publishes live unless `--skip-publish` is given, it takes the key only as an argument, and without `--api-key` it uses the Roblox login cookie it finds on the machine. Run it only when the user asks for it.

## Game Server API

Beta since 2026-12-17, EXPERIMENTAL in the spec. The server stays up between scripts, so one script can set something up and the next can check it. All paths are on the Luau Execution feature page and start with `/game-runtime/v1/universes/{universeId}/places/{placeId}/game-servers`.

- `serverType` is `TEAM_TEST` (up to 5 servers per place, on the latest version or a given one) or `TEAM_CREATE` (one per place, shared with everybody who has it open in Studio; scripts edit the place).
- Order of work: start the server, send tasks, read each task's result and logs, delete the server. It also stops by itself after 3 idle minutes.
- It takes the Luau Execution read and write scopes. Limits: 1 start a second and 12 a minute, 45 other calls a minute.
- A 404 in the first seconds after a start is normal. Retry for up to a minute.
- Tasks on a Team Create server need a key owned by a user. The scopes on that key count inside the script: for Open Cloud calls through `HttpService`, and for `SavePlaceAsync` (`universe:write` saves, `universe:publish` goes live). Roblox will add more engine calls, so an old key can allow more later than it does today. Use a key without other scopes, and leave `universe:publish` off unless the user wants to publish. Team Test tasks do not get the key's scopes.
