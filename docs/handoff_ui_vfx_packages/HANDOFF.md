# Handoff — Brainrot Garden (UI Pet Sim 99, VFX, 12 Packages & ORGAN LAB)

> [!IMPORTANT]
> **Règle Git critique** : pousser **uniquement** sur `copy` (`https://github.com/Vickky83/Brainrot-Garden-Copy.git`). Ne **jamais** pousser sur `origin` (`Vickky83/Brainrot-Garden`) avant validation complète en playtest Roblox Studio.

---

## 1. État actuel du dépôt

| Élément | Valeur |
| :--- | :--- |
| **Workspace local** | `/home/antigravity/Vickky83/Brainrot-Garden` |
| **Branche active** | `main` (tracking `copy/main`, arbre de travail propre) |
| **Dernier commit** | `5d07dae` — *docs(agents): ajoute 4 skills Roblox complémentaires (roblox-best-practices, studio MCP, checks, open-cloud)* |
| **Remote de travail (`copy`)** | `https://github.com/Vickky83/Brainrot-Garden-Copy.git` (à jour sur `5d07dae`) |
| **Remote prod (`origin`)** | `https://github.com/Vickky83/Brainrot-Garden.git` (**lecture seule / ne pas push**) |
| **Mapping Rojo** | `src/shared` → `ReplicatedStorage.Shared` (donc `src/shared/Packages/` → `ReplicatedStorage.Shared.Packages`) |

### Historique des 5 commits livrés sur `copy/main`
1. **`d81f5a2`** — Ajout des 4 skills UI adaptés Roblox (`roblox-ui`, `roblox-ui-craft`, `roblox-ui-motion`, `roblox-ui-review`) + configuration multi-agents ([AGENTS.md](../../AGENTS.md), [CLAUDE.md](../../CLAUDE.md), `.cursor/rules/`, `agents/openai.yaml`).
2. **`92f910b`** — Audit headless et rectifications responsive/motion/craft sur 16 modules client (cibles tactiles `>= 44 px`, dégagement `DynamicThumbstickFrame`, `ReducedMotion`, anti-tofu) + création de [simulate_ui_audit.py](../../tests/simulate_ui_audit.py).
3. **`3c12fc7`** — Vendoring des **12 packages Roblox Luau** dans [src/shared/Packages/](../../src/shared/Packages/README.md) (78 fichiers `.luau`), création de [ClientUIStore.luau](../../src/client/modules/ClientUIStore.luau), [VideComboHud.luau](../../src/client/modules/VideComboHud.luau) et [DevInspectorUI.luau](../../src/client/modules/DevInspectorUI.luau), et câblage initial dans [PetSimMenuTheme.luau](../../src/client/modules/PetSimMenuTheme.luau), [VFXCore.luau](../../src/client/modules/VFXCore.luau) et le HUD/modales.
4. **`f8b1231`** — Polissage complet du vrai **ORGAN LAB** (6 organes radiaux, 3 onglets `Greffer` / `Gènes` / `Fusion ???`, `Éclater`/`360°`, Donor Popover, `Avant → Après`), migration de [BossUI.luau](../../src/client/modules/BossUI.luau) en Pet Sim 99 + `spr` + QHD, finitions PC 27" QHD et hover sur les écrans secondaires, et câblage gameplay réel de `VideComboHud` et `RbxCameraShaker`.
5. **`5d07dae`** — Ajout de **4 skills Roblox complémentaires sans doublon** (`roblox-best-practices` v2.8.0 en mode Adaptive + 45 fiches, `roblox-agent-studio`, `roblox-agent-checks` + `rbx_check.py`, `roblox-agent-cloud` + `rbx_cloud.py`), métadonnées Codex `agents/openai.yaml`, mise à jour `AGENTS.md`/`CLAUDE.md`/Cursor et exclusion `src/shared/Packages/**` dans `.styluaignore`.

---

## 2. Ce qui est livré et vérifié

### A. 12 Packages vendored & état de câblage
Tous les packages sont dans `src/shared/Packages/` et exclus de `selene.toml` (`exclude = ["src/shared/Packages/**"]`).

| Package | Statut | Où il est utilisé |
| :--- | :--- | :--- |
| `spr` | **Actif** | [PetSimMenuTheme.luau](../../src/client/modules/PetSimMenuTheme.luau), [MachineUI.luau](../../src/client/modules/MachineUI.luau), [BossUI.luau](../../src/client/modules/BossUI.luau), [WavePreviewUI.luau](../../src/client/modules/WavePreviewUI.luau), [GameOverUI.luau](../../src/client/modules/GameOverUI.luau), [MachineUIDonorPopover.luau](../../src/client/modules/MachineUIDonorPopover.luau), [VisualFXController.luau](../../src/client/modules/VisualFXController.luau) |
| `CameraShaker` | **Actif** | [VFXCore.luau](../../src/client/modules/VFXCore.luau) (`StepCameraShake`, `TriggerPresetShake`), [MachineUI.luau](../../src/client/modules/MachineUI.luau), [BossUI.luau](../../src/client/modules/BossUI.luau), [VFXZombieStatus.luau](../../src/client/modules/VFXZombieStatus.luau), [VFXAbilities.luau](../../src/client/modules/VFXAbilities.luau) |
| `Charm` | **Actif** | [ClientUIStore.luau](../../src/client/modules/ClientUIStore.luau) (atomes réactifs : `ActiveModal`, `ReducedMotion`, `ComboCount`, `LastShakePreset`) |
| `Vide` | **Actif** | [VideComboHud.luau](../../src/client/modules/VideComboHud.luau) (HUD combo flottant 100% transparent, déclenché par [VFXManager.luau](../../src/client/modules/VFXManager.luau) dès `>= 3` coups sur fenêtre glissante `3.0 s`) |
| `Iris` | **Actif** | [DevInspectorUI.luau](../../src/client/modules/DevInspectorUI.luau) (inspecteur live `F8`, strictement gaté par `RunService:IsStudio() or DevToolsEnabled == true`) |
| `RbxUtil/Signal` | **Actif** | [ClientUIStore.luau](../../src/client/modules/ClientUIStore.luau) (`ComboTriggered`, `ModalChanged`) |
| `RbxUtil/Timer` | **Actif** | [ShopUI.luau](../../src/client/modules/ShopUI.luau) (compte à rebours restock `0.5 s`, fallback `task.spawn`, nettoyage `Trove`) |
| `Spring`, `TableUtil`, `Option` | **Prêts à l'emploi** | Vendored dans `src/shared/Packages/` (utilisables sur demande pour les prochains modules) |
| `SimplePath`, `FastCast2` | **Réservés passe serveur** | Vendored dans `src/shared/Packages/` — volontairement non câblés pour ne pas risquer de régression dans `CombatSimulation.luau` |

> [!NOTE]
> Les dépôts non vendored restent consultables localement sur la VM : `/home/antigravity/roblox-repos` (`lapis`, `chickynoid`, `zap`, `jest-roblox`, `roblox-skills`) et `/home/antigravity/motion-design-repos` (15 libs de référence easing/spring), documentés dans [src/shared/Packages/README.md](../../src/shared/Packages/README.md).

### B. Autres modules UI mis à niveau (`f8b1231`)
- [ShopUI.luau](../../src/client/modules/ShopUI.luau) : `enableHover = true` sur les 6 appels `ApplyCardStyle` + `Timer.new(0.5)`.
- [LeaderboardUI.luau](../../src/client/modules/LeaderboardUI.luau) & [SettingsUI.luau](../../src/client/modules/SettingsUI.luau) : boutons de fermeture responsives (`36`/`44`/`40`) et `MaxSize` PC 27" QHD (`920×660` et `820×680`).
- [WavePreviewUI.luau](../../src/client/modules/WavePreviewUI.luau) : `WavePreviewAnimScale` (`AnimatePopoverOpen`/`SpringStop`) + `MaxSize = 520×380`.
- [MachineUI.luau](../../src/client/modules/MachineUI.luau) & [MachineUIGenesFusionTabs.luau](../../src/client/modules/MachineUIGenesFusionTabs.luau) : `spr`, garde `IsReducedMotion()`, `enableHover = true` sur la liste plantes, les 6 slots organes, les gènes et `Fusion ???`, shakes `Explosion`/`SmallHit`, suppression des emojis système bruts.

### C. Livrables visuels & simulateur interactif
- **Simulateur studio interactif** (`EMOJI_HITS=0`, art 3D intégré, icônes SVG, solveur `spr` analytique, `RbxCameraShaker`, 13 vues vérifiées) : [brainrot_garden_ui_simulator.html](brainrot_garden_ui_simulator.html)
- **Walkthrough détaillé avec carrousels iPhone 17 Pro Max & PC 27" QHD** : [walkthrough.md](WALKTHROUGH.md)
- **Rapport d'audit géométrique & tableau 12 packages** : [rapport_ui_iphone17pm_pc27.md](RAPPORT_UI_IPHONE17PM_PC27.md)

---

## 3. Contrôles qualité passés sur `f8b1231`

Toutes ces commandes sont vertes sur l'état actuel :

```bash
# 1. Formatage Luau (NE JAMAIS lancer stylua sur src/shared/Packages/**)
/home/antigravity/.local/bin/stylua --check \
  src/client/GardenClient.client.luau \
  src/client/modules/PetSimMenuTheme.luau \
  src/client/modules/VFXCore.luau \
  src/client/modules/HudLayoutController.luau \
  src/client/modules/GameOverUI.luau \
  src/client/modules/MachineUI.luau \
  src/client/modules/MachineUIDonorPopover.luau \
  src/client/modules/MachineUIGenesFusionTabs.luau \
  src/client/modules/BossUI.luau \
  src/client/modules/LeaderboardUI.luau \
  src/client/modules/SettingsUI.luau \
  src/client/modules/WavePreviewUI.luau \
  src/client/modules/ShopUI.luau \
  src/client/modules/VisualFXController.luau \
  src/client/modules/VFXManager.luau \
  src/client/modules/VFXZombieStatus.luau \
  src/client/modules/VFXAbilities.luau \
  src/client/modules/ClientUIStore.luau \
  src/client/modules/VideComboHud.luau \
  src/client/modules/DevInspectorUI.luau

# 2. Lint Selene
/home/antigravity/.local/bin/selene src/
# -> 0 errors, 0 warnings, 0 parse errors

# 3. Audit headless UI & Packages
python3 tests/simulate_ui_audit.py
# -> Packages vendored : 12/12 | 0 BLOQUANTS, 0 AVERTISSEMENTS (exit 0)
```

---

## 4. Checklist de playtest dans Roblox Studio

1. Cloner ou synchroniser la branche `main` de `https://github.com/Vickky83/Brainrot-Garden-Copy.git` via Rojo (`rojo serve`).
2. Lancer un **Play Solo** puis tester en **Device Emulator** (`iPhone` paysage + `2560×1440` PC 27").
3. Vérifier ces 6 parcours :
   - **HUD & Combo (`VideComboHud`)** : vérifier qu'aucune boîte grise n'encadre le HUD, enchaîner `>= 3` coups de combat en moins de `3 s` → le badge combo flottant ressort en spring.
   - **ORGAN LAB (`MachineUI`)** : ouvrir le labo, tester la liste plantes à gauche, les 3 onglets (`Greffer` / `Gènes` / `Fusion ???`), les 6 slots radiaux (`Coiffe`, `Pétales`, `Tige`, `Bras`, `Cœur`, `Racines`), le clic sur un organe (Donor Popover), `Éclater` / `360°`, et l'animation de greffe/fusion + shake `RbxCameraShaker`.
   - **Coffre Boss (`BossUI`)** : déclencher un boss → vérifier le shake `BossArrival`, la barre HP spring, puis l'ouverture du coffre Pet Sim 99 « 1 graine parmi 3 » avec hover sur les 3 cartes.
   - **Écrans secondaires** : ouvrir `ShopUI` (hover cartes + timer restock `Timer.new`), `WavePreviewUI` (popover spring), `LeaderboardUI` et `SettingsUI` (taille QHD + bouton fermer).
   - **Mode `ReducedMotion`** : activer l'option dans `SettingsUI` → vérifier la coupe des shakes et des animations spring/pulse.
   - **Inspecteur `Iris` (`F8`)** : appuyer sur `F8` dans Studio (ou activer l'attribut `ReplicatedStorage:SetAttribute("DevToolsEnabled", true)`) → inspecter l'état live `Charm`, déclencher des tests de combo/shake.

---

## 5. Prochaines étapes recommandées (Backlog)

1. **Validation Studio → Promotion vers `origin`** : une fois le playtest Studio validé, ouvrir une PR ou pousser `copy/main` vers `origin/main` (`Vickky83/Brainrot-Garden`).
2. **Passe serveur dédiée (optionnelle)** : exploiter `SimplePath` (navigation ennemis) et `FastCast2` (projectiles plantes) dans `src/server/` avec tests de non-régression dédiés autour de `CombatSimulation.luau`.
3. **Micro-polish restant (optionnel)** : nettoyer les derniers emojis système éventuels dans les panneaux secondaires mineurs (ex. `CodexUI`) et basculer d'autres boucles `task.spawn` vers `Packages/Timer` ou `Packages/TableUtil` si utile.

---

## 6. Prompt prêt à copier-coller (nouvelle session Antigravity / Codex / Cursor)

```text
Contexte projet : Brainrot Garden (Roblox Luau + Rojo), workspace `/home/antigravity/Vickky83/Brainrot-Garden`.
Branche `main` synchronisée avec le remote `copy` (`Vickky83/Brainrot-Garden-Copy`) au commit `5d07dae`.

Règles strictes :
- Lire d'abord `AGENTS.md` et les skills Roblox adaptés dans `.agents/skills/` (`roblox-ui*`, `roblox-best-practices` en Adaptive Mode, `roblox-agent-studio`, `roblox-agent-checks`, `roblox-agent-cloud`).
- Ne JAMAIS pousser sur `origin` (`Vickky83/Brainrot-Garden`) ; pousser uniquement sur `copy`.
- Ne JAMAIS lancer `stylua` sur `src/shared/Packages/**` (exclu dans `.styluaignore` et `selene.toml`).
- Préserver la DA verrouillée : HUD flottant 100% transparent (zéro boîte grise) + menus Pet Sim 99 / TDAH-Pro (`PetSimMenuTheme.luau`), `--!strict`, nettoyage `Trove`, support `ReducedMotion`.
- Avant tout commit, vérifier : `rbx_check.py` / `stylua --check src/` + `selene src/` (0 erreurs/warnings) + `python3 tests/simulate_ui_audit.py` (0 bloquant).

État actuel (`5d07dae`) :
- 12 packages vendored dans `src/shared/Packages/` (`spr`, `CameraShaker`, `Charm`, `Vide`, `Iris`, `Signal`, `Timer`, `Spring`, `TableUtil`, `Option`, `SimplePath`, `FastCast2`).
- Passe UI client + VFX + ORGAN LAB + BossUI + ShopUI + écrans secondaires + `VideComboHud` + `DevInspectorUI` (F8) terminée et vérifiée.
- `SimplePath` et `FastCast2` sont prêts mais réservés à une passe serveur dédiée.

Prochaine mission : [décrire ici la suite : retours playtest Studio / passe serveur SimplePath+FastCast2 / nouveau panneau UI]
```
