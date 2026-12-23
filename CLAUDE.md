# CLAUDE.md — Instructions Claude Code (Brainrot Garden)

Avant toute action dans ce dépôt, **lire impérativement** :
1. `AGENTS.md` (règles globales du projet et table de routage obligatoire des skills).
2. `SESSION_HANDOFF.md` et `GEMINI.md` (état courant du jeu `Jardin1212` et DA verrouillée).
3. `docs/CHARTE_JUICE_VFX_ANIMATIONS.md` avant tout travail 3D, animation, VFX ou son.

## Skills locaux obligatoires (`.agents/skills/`)
Charger le `SKILL.md` adapté à la tâche avant de coder :
- **Projet & Luau :** `.agents/skills/roblox-brainrot-garden/SKILL.md`, `.agents/skills/roblox-luau/SKILL.md`
- **Réseau & Sécurité :** `.agents/skills/roblox-networking-security/SKILL.md`
- **UI, Craft Anti-AI Slop, Motion & Audit :** `.agents/skills/roblox-ui/SKILL.md`, `.agents/skills/roblox-ui-craft/SKILL.md`, `.agents/skills/roblox-ui-motion/SKILL.md`, `.agents/skills/roblox-ui-review/SKILL.md`
- **Librairies open-source Roblox :** `.agents/skills/roblox-combat-systems/SKILL.md`
- **Plafonds Roblox, perf device, monétisation, diagnostic & patterns (45 fiches, mode Adaptive) :** `.agents/skills/roblox-best-practices/SKILL.md`
- **Studio MCP, checks headless (`rbx_check.py`) & Open Cloud (`rbx_cloud.py`) :** `.agents/skills/roblox-agent-studio/SKILL.md`, `.agents/skills/roblox-agent-checks/SKILL.md`, `.agents/skills/roblox-agent-cloud/SKILL.md`
- **Blender 5.3 / 3D :** `.agents/rules/regles-3d-artisan.md` + `.agents/skills/blender-*/SKILL.md`

## Règles rapides
- Répondre **en français** et commenter chaque nouveau module Luau **en français**.
- Toujours utiliser `--!strict`, `Trove.luau`, `PetSimMenuTheme.luau` pour les menus, et garder le HUD principal flottant et transparent.
- Valider toute modification Luau avec `selene src/` (`0` erreur) et `stylua --check src/`.
