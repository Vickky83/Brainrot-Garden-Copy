# AGENTS.md — Instructions Obligatoires (Codex, Claude Code, Cursor, Antigravity)

Ce dépôt contient **Brainrot Garden** (`Jardin1212`), un jeu Roblox tower-defense modulaire en **Luau** (`Rojo`, `Rokit`, `Selene`, `StyLua`, `Lune`) accompagné d'un pipeline **Blender 5.3**.

---

## 1. Lecture Obligatoire en Début de Session
Avant de modifier du code Luau, de l'UI, des VFX, des scripts Blender ou Roblox Studio, **toujours lire dans cet ordre** :
1. **`SESSION_HANDOFF.md`** — état courant exact, version Studio, IDs actifs et prochaine étape validée.
2. **`GEMINI.md`** — règles projet complètes (DA verrouillée, pipeline 3D, budget réseau 20 joueurs, sauvegarde Git/Drive).
3. **`docs/CHARTE_JUICE_VFX_ANIMATIONS.md`** — obligatoire avant tout nouveau modèle 3D, animation, VFX ou son (cible officielle : **Version B — Niveau 4**, `JuiceConfig.DEFAULT_MODE = "B"`).
4. **Les skills locaux adaptés dans `.agents/skills/`** selon la tâche (voir table de routage ci-dessous).
5. Si le MCP `Roblox_Studio` est connecté : appeler `list_roblox_skills` + `get_best_practices` avant toute utilisation d'API Roblox avancée.

---

## 2. Routage Obligatoire des Skills (`.agents/skills/`)
Toujours lire le `SKILL.md` correspondant **avant** d'implémenter ou de revoir une modification :

| Type de tâche | Skills obligatoires à lire (`.agents/skills/`) |
|---|---|
| **Architecture & règles projet `Jardin1212`** | `.agents/skills/roblox-brainrot-garden/SKILL.md` |
| **Tout code Luau (client, serveur, partagé)** | `.agents/skills/roblox-luau/SKILL.md` |
| **Sécurité, `RemoteEvent`, économie, DataStore, budget réseau 20 joueurs** | `.agents/skills/roblox-networking-security/SKILL.md` |
| **Création / refonte d'UI Roblox (HUD, boutiques, cartes, modales)** | `.agents/skills/roblox-ui/SKILL.md` **+** `.agents/skills/roblox-ui-craft/SKILL.md` |
| **Animations UI, micro-interactions, ressorts, transitions, feedback tactile** | `.agents/skills/roblox-ui-motion/SKILL.md` |
| **Revue / audit UI & motion (mobile, desktop, anti-tofu, anti-AI slop)** | `.agents/skills/roblox-ui-review/SKILL.md` |
| **Choix / intégration de librairies Roblox open-source (`spr`, `FastCast2`, `Zap`, `Charm`, `Vide`, `Iris`, `Jest`, etc.)** | `.agents/skills/roblox-combat-systems/SKILL.md` |
| **Plafonds plateforme Roblox, perf mobile/device, monétisation/Policy, publication, live-ops, diagnostic bug & patterns système (45 fiches à la demande)** | `.agents/skills/roblox-best-practices/SKILL.md` *(mode **Adaptive** : les conventions projet Brainrot Garden `--!strict`, commentaires FR, `Trove`, `PetSimMenuTheme` et `roblox-ui-*` restent prioritaires)* |
| **Connexion MCP Roblox Studio, boucle playtest-and-verify & skills internes Studio (`rbx-debug`, `rbx-perf-profiling`, etc.)** | `.agents/skills/roblox-agent-studio/SKILL.md` |
| **Vérification sans Studio (`rbx_check.py` : Rojo, Selene, StyLua, `luau-lsp`, Lune) & CI GitHub Actions** | `.agents/skills/roblox-agent-checks/SKILL.md` |
| **Roblox Open Cloud (`rbx_cloud.py` : Luau Execution serveur, tests Jest CI, upload/publish `.rbxl`)** | `.agents/skills/roblox-agent-cloud/SKILL.md` |
| **Travail 3D Blender (modélisation, rig, animation, PBR, baking, export Roblox)** | `.agents/rules/regles-3d-artisan.md` **+** les skills `.agents/skills/blender-*/SKILL.md` adaptés |

> **Codex :** chaque skill sous `.agents/skills/<nom>/` dispose d'un `SKILL.md` et d'un `agents/openai.yaml` (`$roblox-ui-craft`, `$roblox-ui-motion`, `$roblox-ui-review`, `$roblox-combat-systems`, `$roblox-ui`, `$roblox-luau`, `$roblox-networking-security`, `$roblox-brainrot-garden`, `$roblox-best-practices`, `$roblox-agent-studio`, `$roblox-agent-checks`, `$roblox-agent-cloud`, `$blender-*`).

---

## 3. Règles Non-Négociables du Projet
- **Langue :** répondre à l'utilisateur **en français** et ajouter des **commentaires explicatifs en français** dans chaque nouveau fichier ou module Luau créé.
- **Luau strict & modulaire :** `--!strict` en ligne 1, `game:GetService(...)`, `task.*` (jamais `wait()`), nettoyage systématique des connexions/tweens/instances via `src/shared/Trove.luau`, jamais de Knit.
  - `src/client/GardenClient.client.luau` et `src/GardenServer.server.luau` restent des orchestrateurs légers ; toute logique va dans `src/client/modules/` ou `src/server/`.
- **DA UI verrouillée (« HUD Flottant Transparent + Menus Pet Simulator 99 / TDAH-Pro ») :**
  - HUD principal (`HudLayoutController.luau`) : **flottant et transparent** (aucun panneau gris derrière TopBar, boutons latéraux ou Hotbar).
  - Menus & fenêtres : réutiliser **`src/client/modules/PetSimMenuTheme.luau`**, `UIHelpers.luau` et `UISkinHelper.luau` (jamais de `UIGradient` direct sur un `TextButton` avec texte ; toujours passer par `__PetSimAutoLabel` ; zéro caractère Unicode tofu `▯` ; zéro `UIPadding`/`UIListLayout` directement sur un conteneur skinné ; cibles tactiles `>= 44×44 px` vérifiées sur Galaxy A06 `800×360` et PC `1920×1080`).
- **Sécurité & réseau 20 joueurs :** validation serveur stricte (zéro confiance client, anti-`NaN`/`inf`, rate-limit par joueur), et pour le visuel pur : **`UnreliableRemoteEvent` + filtrage de proximité `<= 95 studs` + micro-batching `~0.06 s`** (`< 2 Ko/s` / joueur).
- **Règles 3D / `Motor6D` :** ne jamais casser les règles de `AssetRegistry.NormalizeModel` (organes `Organ_*` désancrés `Anchored = false, Massless = true`, seul `Root` ancré sur `IsMotor6DRigged == true`) ni écraser `blender/assets/brainrot_v3_sculpt_backup/`.

---

## 4. Commandes de Vérification (Avant Commit / PR)
```bash
# Lint Luau (0 erreur requise)
selene src/

# Vérification du formatage Luau
stylua --check src/
```
- En session Roblox Studio : vérifier par `screen_capture` (PC + Mobile) + playtest (`0` erreur Lua) avant `save_place`.
- Ne jamais affirmer qu'un test, lint ou rendu est passé sans l'avoir réellement exécuté.
