# Packages Roblox intégrés (`ReplicatedStorage.Shared.Packages`)

Ce dossier regroupe les modules communautaires Roblox / Luau compatibles avec **Brainrot Garden** (mappés automatiquement par `default.project.json` sous `ReplicatedStorage.Shared.Packages`), en complément de `Trove.luau` déjà présent dans `src/shared/`.

## 1. Librairies intégrées (9 dépôts / 12 modules)

| Module | Source | Statut dans Brainrot Garden | Rôle principal |
| :--- | :--- | :--- | :--- |
| **`spr.luau`** | `Fraktality/spr` | **Actif (UI & HUD)** | Physique ressort analytique (`PetSimMenuTheme.SpringTarget`, `AnimateModalOpen`, `AnimatePopoverOpen`, `WireCardHover`, `AnimateCounterPulse`, `wireMicroPress`, Hotbar lift, toast entrance). |
| **`CameraShaker/`** | `Sleitnick/RbxCameraShaker` | **Actif (VFX 3D)** | Secousses caméra Perlin fluides pilotées dans `VFXCore.luau` (`BossArrival`, `BossStomp`, `Explosion`, `SmallHit`), coupées automatiquement en mode `Léger` / `Effets réduits`. |
| **`Signal.luau`** | `Sleitnick/RbxUtil` (`signal`) | **Actif (UI / Store)** | Événement `PetSimMenuTheme.ReducedMotionChanged` et propagation réactive sans coupler les modules. |
| **`Charm/`** | `littensy/charm` | **Actif (UI Store)** | Atomes réactifs dans `ClientUIStore.luau` (`Cash`, `OrganParts`, `HouseHp`, `Wave`, `Combo`, `HudScale`, `ReducedMotion`, `OpenPanel`). |
| **`Vide/`** | `centau/vide` | **Actif (HUD)** | Composant UI réactif + `Vide.spring` dans `VideComboHud.luau` (badge de combo flottant transparent déclenché à partir de `x2`). |
| **`Iris/`** | `SirMallard/Iris` | **Actif (Dev / Studio)** | Inspecteur temps réel **`F8`** dans `DevInspectorUI.luau` (réglage live des ressorts `spr`, état `Charm`, boutons de test `CameraShaker` et combo `Vide`), strictement masqué hors Studio / `DevToolsEnabled`. |
| **`Spring.luau`**, **`TableUtil.luau`**, **`Option.luau`**, **`Timer.luau`** | `Sleitnick/RbxUtil` | **Disponible** | Utilitaires Luau prêts à importer (`Timer` réutilise `script.Parent.Signal` voisin). |
| **`SimplePath.luau`** | `grayzcale/simplepath` | **Disponible (prêt)** | Pathfinding zombie avancé avec gestion des obstacles et waypoints (non branché sur le combat actuel pour éviter toute régression). |
| **`FastCast2/`** | `XanTheDragon/FastCast2` | **Disponible (prêt)** | Simulation balistique/raycast parallèle pour futurs projectiles rapides (non branché sur le combat actuel). |

> **Rappel lint** : ces fichiers tiers sont exclus de `selene` via `exclude = ["src/shared/Packages/**"]` dans `selene.toml` et ne doivent pas être reformatés par `stylua` afin de préserver les sources amont intactes.

## 2. Dépôts volontairement non copiés dans `src/shared/Packages/`

### 4 dépôts Roblox incompatibles ou redondants au runtime
- **`lapis`** : couche DataStore en conflit direct avec `src/server/ProfileStore.luau` et dépendante d'un package `Promise` externe.
- **`chickynoid`** : réécriture complète du contrôleur de personnage FPS/rollback serveur (inadaptée à un *tower-defense* de jardin).
- **`zap`** : compilateur CLI Rust externe (génération de code réseau), pas un module `.luau` à exécuter directement.
- **`jest-roblox`** : harnais de test dépendant de Wally / React Lua pour environnements Jest.

### 15 dépôts Motion Design Web / JS / Python
Les dépôts `motion`, `anime`, `lottie-web`, `konva`, `manim`, `motion-canvas`, `two.js`, `lume`, `shifty`, `ola`, `TweenJS`, `gifenc`, `blender`, `affectui` et `skills` ne sont **pas exécutables dans Roblox Studio**. Leurs principes d'animation (courbes, ressorts, asymétrie entrée/sortie, hiérarchie, micro-interactions, *reduced motion*) sont intégrés dans `.agents/skills/roblox-ui-motion/SKILL.md`, `.agents/skills/roblox-ui-craft/SKILL.md` et le simulateur HTML interactif.
