# Brainrot Garden

Brainrot Garden is an experimental, modular Roblox tower-defense game written in Luau. Players assemble plants from interchangeable organs, place them in a garden, and defend it against waves of zombies.

This repository contains the source code and production material for Brainrot Garden. It is published so other Roblox and Luau developers can study, reuse, and improve its systems.

## What is included

- Server systems for combat, waves, quests, weather, retention, shops, plots, and progression
- Client systems for HUD, menus, VFX, animation, audio, tutorials, and mobile-friendly interfaces
- Shared configuration and gameplay systems for plants, zombies, genetics, economy, and visual effects
- Rojo, Rokit, StyLua, and Selene configuration

## What is not included

- 3D models, textures, audio files, and other game assets
- Roblox place files and private service configuration
- Credentials or private account data

The complete game also depends on Roblox place content and uploaded assets, so the repository is primarily a source-code and systems reference.

## Project goals

- Make modular Luau game architecture easier to understand
- Share practical patterns for server-authoritative Roblox gameplay
- Explore accessible, readable interfaces for fast-paced mobile games
- Document the maintenance work behind a large hobby game: review, testing, releases, security, and refactoring

## Development

The project uses:

- [Rojo](https://rojo.space/) for syncing source files with Roblox Studio
- [Rokit](https://github.com/rojo-rbx/rokit) for tool management
- [StyLua](https://github.com/JohnnyMorganz/StyLua) for formatting
- [Selene](https://github.com/Kampfkarren/selene) for linting

Source code lives under `src/`:

- `src/server/` — server-authoritative gameplay services
- `src/client/` — client interface, VFX, animation, and interaction systems
- `src/shared/` — shared configuration and gameplay modules

## AI Agent Skills (Codex, Claude Code, Cursor, Antigravity)

Project instructions and adapted Roblox skills live in the repository so AI coding agents follow the same Luau, UI, motion, security, and Blender conventions automatically:

- `AGENTS.md` — primary entrypoint for **OpenAI Codex** and multi-agent tools
- `CLAUDE.md` — entrypoint for **Claude Code**
- `GEMINI.md` — entrypoint for **Antigravity / Gemini**
- `.cursor/rules/brainrot-garden-skills.mdc` — always-apply rule for **Cursor**
- `.agents/skills/` — adapted Roblox skills (`roblox-luau`, `roblox-ui`, `roblox-ui-craft`, `roblox-ui-motion`, `roblox-ui-review`, `roblox-networking-security`, `roblox-combat-systems`, `roblox-brainrot-garden`, each with `SKILL.md` + `agents/openai.yaml`) and Blender 5.3 skills

## Contributing

Issues and pull requests are welcome, especially for:

- Luau correctness and type safety
- Performance on mobile devices
- Accessibility and interface readability
- Documentation and examples
- Security review of remotes and server validation

Please keep changes focused and explain the gameplay or maintenance problem they solve.

## License

The source code in this repository is available under the MIT License. See `LICENSE`.

The MIT License applies to the source code. Game names, artwork, audio, and other creative assets remain reserved unless a file explicitly says otherwise.
