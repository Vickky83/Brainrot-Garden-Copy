# Contributing to Brainrot Garden

Thank you for helping improve this experimental Roblox tower-defense game and its reusable Luau patterns. Contributions that make the public source easier to understand, validate or reuse are welcome. Read [README.md](README.md) for what is and is not included; missing unpublished Roblox place content, 3D assets or private service configuration may prevent a full playtest from a fresh clone.

## Start with the public source

Install [Rokit](https://github.com/rojo-rbx/rokit) using its official instructions and make sure its tool shims are on your PATH. From a terminal:

```bash
git clone https://github.com/Vickky83/Brainrot-Garden-Copy.git
cd Brainrot-Garden-Copy
rokit install
```

[rokit.toml](rokit.toml) pins Rojo, Selene, StyLua and Lune. For source inspection and isolated changes, you do not need a production Roblox account, private place, API token, or cloud credentials.

## Navigate the architecture

The checked-in [default.project.json](default.project.json) defines the Rojo mapping:

| Source path | Roblox DataModel destination | Responsibility |
| --- | --- | --- |
| `src/shared/` | `ReplicatedStorage.Shared` | Shared configuration and modules |
| `src/GardenServer.server.luau` | `ServerScriptService.GardenServer` | Server entry point; initializes and coordinates services |
| `src/server/` | `ServerScriptService.Modules` | Authoritative gameplay, persistence and validation |
| `src/client/GardenClient.client.luau` | `StarterPlayer.StarterPlayerScripts.GardenClient` | Client entry point; orchestrates the player experience |
| `src/client/modules/` | `StarterPlayer.StarterPlayerScripts.Modules` | Client HUD, menus and other controllers |

For a shared gameplay configuration or client/server boundary, trace the relevant entry points before introducing new dependencies. For server changes, treat the client as untrusted: validate arguments and ownership, enforce rate limits and preserve data on failed loads. For Luau changes use the project conventions in [AGENTS.md](AGENTS.md) (strict types, modular services, explicit cleanup via Trove and explanatory French comments).

## Reproduce checks

Run the repository's existing static-check helper from the root (Python 3.9+):

```bash
python3 .agents/skills/roblox-agent-checks/scripts/rbx_check.py .
```

It reports Rojo build and sourcemap, lint, formatting, optional type analysis and optional Lune tests as pass/fail/skip. A skipped check is not a pass. Type analysis requires luau-lsp and the Roblox type definitions; the helper's `--fetch-defs` option downloads the definitions. To run a particular pure-Luau test, use its `--lune PATH` option with an existing test script.

To run the individual checks directly:

```bash
selene src/
stylua --check src/
```

The project's lint and formatting configuration excludes vendored packages in `src/shared/Packages/`; do not reformat those packages. Report exact commands and observed results rather than claiming that a Studio playtest was successful when it did not run. For more detail see the [verification skill](.agents/skills/roblox-agent-checks/SKILL.md).

## Reuse the AI-agent guidance

This fork of the game includes repository instructions for Codex, Claude Code, Gemini and Cursor. Contributors can consult these guidelines even without using an AI agent.

- [Luau standards](.agents/skills/roblox-luau/SKILL.md)
- [Server/network security](.agents/skills/roblox-networking-security/SKILL.md)
- [UI and motion review](.agents/skills/roblox-ui-review/SKILL.md)
- [Verification without Studio](.agents/skills/roblox-agent-checks/SKILL.md)

The local skills are project-adapted guidance, not a standalone Roblox library or a promise that a specific AI tool has been tested. Review proposed code independently.

## Accessibility review

The project already prioritizes readable mobile interfaces. Useful future contributions include testing touch-target size, text readability, safe zones and non-colour-only indicators; investigating reduced-motion options and predictable controls; and reporting barriers with reproducible screenshots on small and large displays. These are engineering goals, not established educational, disability-specific or therapeutic outcomes. Do not collect student or health information in an issue, test fixture, screenshot or pull request.

## Submit a focused pull request

Include:

1. What problem is addressed, and how to reproduce it.
2. The modules or documentation affected, and why the change belongs there.
3. Commands and results for checks actually run; note failures and skipped checks.
4. For a UI change, before/after screenshots if available and any unverified device constraints.
5. For a security-sensitive change, describe the boundary and validation tests without posting credentials, user data or private service details.

Avoid unrelated changes, unpublished assets, place backups and secrets. Keep code ownership and license attribution intact; see [LICENSE](LICENSE). If a report contains a security flaw that exposes real player data or live services, do not publish exploit steps or personal data in a public issue; first coordinate remediation with the maintainer.
