# Rapport d'intégration UI & Packages Roblox — Brainrot Garden

> [!NOTE]
> Ce rapport documente l'intégration complète des **12 packages Luau compatibles** dans `src/shared/Packages/` (78 fichiers `.luau`, automatiquement mappés vers `ReplicatedStorage.Shared.Packages` par Rojo), le câblage actif des moteurs UI/VFX dans le client, la refonte du simulateur interactif sans aucun emoji système (`EMOJI_HITS=0`) et les **9 rendus PNG** haute résolution capturés via Playwright + Chrome.

## 1. Intégration des 12 packages Roblox (`src/shared/Packages/`)

| # | Package | Rôle dans Brainrot Garden | Statut | Modules client câblés |
|---|---|---|---|---|
| 1 | `spr.luau` | Solveur de ressorts analytiques (Fraktality) pour micro-pressions, ouvertures modales/popovers, pulses compteurs (`<= 1.26x`), survol cartes et lift Hotbar | **Câblé actif** | [`PetSimMenuTheme.luau`](../../src/client/modules/PetSimMenuTheme.luau), [`HudLayoutController.luau`](../../src/client/modules/HudLayoutController.luau), [`GardenClient.client.luau`](../../src/client/GardenClient.client.luau), [`GameOverUI.luau`](../../src/client/modules/GameOverUI.luau), [`MachineUIDonorPopover.luau`](../../src/client/modules/MachineUIDonorPopover.luau), [`VisualFXController.luau`](../../src/client/modules/VisualFXController.luau) |
| 2 | `CameraShaker/` | Secousses caméra fluides Perlin (`BossArrival`, `BossStomp`, `Explosion`, `SmallHit`), désactivées automatiquement en mode `Effets réduits` ou `Leger` | **Câblé actif** | [`VFXCore.luau`](../../src/client/modules/VFXCore.luau) (`StepCameraShake`, `TriggerPresetShake`, `triggerCameraMicroShake`) |
| 3 | `Charm/` | Store d'état client réactif (`Cash`, `OrganParts`, `HouseHp`, `Wave`, `Combo`, `HudScale`, `ReducedMotion`, `OpenPanel`, `JuiceMode`, `LastShakePreset`) | **Câblé actif** | [`ClientUIStore.luau`](../../src/client/modules/ClientUIStore.luau), [`GardenClient.client.luau`](../../src/client/GardenClient.client.luau), [`HudLayoutController.luau`](../../src/client/modules/HudLayoutController.luau) |
| 4 | `Vide/` | Badge de combo flottant 100 % transparent (`COMBO x5` / `SERIE CHAUDE`) animé via `Vide.spring` et démonté proprement via `Vide.root` + `Trove` | **Câblé actif** | [`VideComboHud.luau`](../../src/client/modules/VideComboHud.luau), [`GardenClient.client.luau`](../../src/client/GardenClient.client.luau) |
| 5 | `Iris/` | Inspecteur dev Studio live (touche `F8`, strictement bloqué hors `RunService:IsStudio()` / `DevToolsEnabled == true`) avec métriques `Charm`, sliders `spr` live et tests `CameraShaker` / `Vide` | **Câblé actif** | [`DevInspectorUI.luau`](../../src/client/modules/DevInspectorUI.luau), [`GardenClient.client.luau`](../../src/client/GardenClient.client.luau) |
| 6 | `Signal.luau` | Signal typé découplé (`ReducedMotionChanged`, `StateChanged`) issu de `RbxUtil` | **Câblé actif** | [`PetSimMenuTheme.luau`](../../src/client/modules/PetSimMenuTheme.luau), [`ClientUIStore.luau`](../../src/client/modules/ClientUIStore.luau) |
| 7 | `Spring.luau` | Utilitaire ressort classique (`RbxUtil`) pour mouvements secondaires 3D/caméra | Disponible dans `Packages/` | — |
| 8 | `TableUtil.luau` | Utilitaires de manipulation de tables immuables (`RbxUtil`) | Disponible dans `Packages/` | — |
| 9 | `Option.luau` | Type optionnel sûr (`Some` / `None`) pour logique partagée | Disponible dans `Packages/` | — |
| 10 | `Timer.luau` | Timers cycliques propres et annulables | Disponible dans `Packages/` | — |
| 11 | `SimplePath.luau` | Pathfinding wrapper robuste pour l'IA zombies côté serveur | Disponible dans `Packages/` | — |
| 12 | `FastCast2/` | Raycasting balistique pour futurs projectiles physiques rapides | Disponible dans `Packages/` | — |

### Pourquoi certains dépôts clonés ne sont pas dans `src/shared/Packages/` ?

- **Serveur / compilateur / tests uniquement (non-UI client) :** `lapis` (DataStore serveur), `chickynoid` (moteur personnage serveur/prédiction incompatible avec le rig standard), `zap` (compilateur IDL réseau hors-ligne générant du Luau) et `jest-roblox` (runner de tests unitaires).
- **15 dépôts motion-design web / JS / Python (`anime`, `motion`, `lottie-web`, `manim`, `blender`, `konva`, `two.js`, `lume`, `affectui`, `gifenc`, `motion-canvas`, `ola`, `shifty`, `TweenJS`, `skills`) :** bibliothèques JavaScript/Python pour le web et le rendu hors-ligne, non exécutables dans la VM Luau de Roblox ; leurs principes de ressorts physiques et d'easing servent de référence dans [`src/shared/Packages/README.md`](../../src/shared/Packages/README.md) et le simulateur HTML.

## 2. Vérifications automatiques exécutées

| Contrôle | Commande | Résultat vérifié |
|---|---|---|
| Formatage Luau (10 fichiers modifiés/créés) | `stylua --check` (hors `src/shared/Packages/`) | `STYLUA=OK` |
| Lint statique (`selene.toml` exclut `Packages/**`) | `selene src/` | `0 errors, 0 warnings, 0 parse errors` (`SELENE=OK`) |
| Audit UI & intégration packages | `python3 tests/simulate_ui_audit.py` | `Packages vendored : 12/12`, `0 BLOQUANTS, 0 AVERTISSEMENTS` (`AUDIT_EXIT=0`) |
| Simulateur HTML — zéro emoji système | Regex Unicode `U+1F300–1FAFF`, `U+2600–27BF` | `EMOJI_HITS=0` (art 3D base64 + icônes SVG vectorielles pures) |
| Capture Playwright Chrome (9 PNGs) | `scratch/capture_renders.py` | `9/9 [OK]`, 0 erreur JS |

### Géométrie vérifiée par `tests/simulate_ui_audit.py`

| Appareil | Safe-frame | Échelle HUD | Menu | Ligne Drawer | `LeftNavY` (vs joystick) | `InspectScale` |
|---|---:|---:|---:|---:|---:|---:|
| Galaxy A06 (`800×360`) | `705×280` | `0.72x` | `44.6px` | `44.6px` | `48px` (thumb `93px`) | `0.66x` |
| iPhone 17 Pro Max (`956×440`) | `832×361` | `0.84x` | `47.0px` | `45.4px` | `60px` (thumb `120px`) | `0.84x` |
| iPad 10th Gen (`1180×820`) | `1180×740` | `1.00x` | `54.0px` | `44.0px` | `292px` (thumb `247px`) | `1.00x` |
| PC 27" FHD (`1920×1080`) | `1920×1080` | `1.12x` | `60.5px` | `49.3px` | `437px` (thumb `360px`) | `1.00x` |
| PC 27" QHD (`2560×1440`) | `2560×1440` | `1.24x` | `67.0px` | `54.6px` | `591px` (thumb `480px`) | `1.16x` |

## 3. Rendus visuels — iPhone 17 Pro Max (`956×440 @2x`)

Correctifs clés visibles : HUD flottant 100 % transparent (zéro boîte grise), `Labo / Shop / Bonus` en rangée horizontale haut-gauche totalement dégagée au-dessus de `DynamicThumbstickFrame`, zéro retour à la ligne (`1 450 $`, `LANCER VAGUE`, `50 $`–`400 $`), chiffres clavier masqués sur tactile, boutons `Fermer` `44×44 px`, reflets spéculaires Pet Sim 99 et badge combo `Vide` flottant.

![iPhone 17 Pro Max — HUD Avant (collision joystick, boîtes grises, badges clavier)](renders/render_iphone17pm_hud_before.jpg)

![iPhone 17 Pro Max — HUD Après (transparent, LeftNav horizontal hors joystick, Combo Vide x5)](renders/render_iphone17pm_hud_after.jpg)

![iPhone 17 Pro Max — Boutique Après (art 3D, icônes SVG, reflet Pet Sim 99)](renders/render_iphone17pm_shop_after.jpg)

![iPhone 17 Pro Max — Labo Bio-Fusion Après (Champi-Cactus Cyber, Base & Donneur 3D)](renders/render_iphone17pm_labo_after.jpg)

## 4. Rendus visuels — PC 27" QHD (`2560×1440 @1x`)

Améliorations clés : échelle HUD portée de `1.00x` à `1.24x` (`Menu` `67 px`), modales Boutique et Labo élargies à `1160 px` avec rayons concentriques `22 → 14 → 10` et ombre portée renforcée (`0.72`), portraits `BASE`/`DONNEUR` cadrés `1:1` sans recadrage du museau ou de la couronne, badge `Vide` flottant et inspecteur dev `Iris (F8)` positionné sous `PARCELLE • 14m`.

![PC 27" QHD — HUD Avant (échelle 1.00x, boîtes grises)](renders/render_pc27_hud_before.jpg)

![PC 27" QHD — HUD Après (échelle 1.24x, HUD transparent, Combo Vide x5)](renders/render_pc27_hud_after.jpg)

![PC 27" QHD — Boutique Après (grille 6 cartes 3D, reflet spéculaire, zéro emoji)](renders/render_pc27_shop_after.jpg)

![PC 27" QHD — Labo Bio-Fusion Après (cartes Base/Donneur 1:1 équilibrées avec pills de stats)](renders/render_pc27_labo_after.jpg)

![PC 27" QHD — Inspecteur Dev Iris (F8) actif sous MiniCompass avec sliders spr et tests CameraShaker/Vide](renders/render_pc27_iris_after.jpg)

## 5. Simulateur interactif & Walkthrough complet

- Consultez [`walkthrough.md`](WALKTHROUGH.md) pour la galerie finale incluant le **vrai `ORGAN LAB` (6 organes radiaux, Popover Donneur, `Fusion ???`)**, le **`Coffre Boss` Pet Sim 99** et la **`Barre Boss`**.
- Ouvrez [`brainrot_garden_ui_simulator.html`](brainrot_garden_ui_simulator.html) pour tester en direct :
  - Les présets `iPhone 17 PM`, `PC 27" QHD`, `PC 27" FHD`, `Galaxy A06` et la comparaison `Avant / Après`.
  - Le vrai **`ORGAN LAB`** (onglets `Greffer`, `Gènes`, `Fusion ???`, clic sur les 6 organes radiaux, bouton `Éclater`/`360°`, Popover Donneur).
  - Les écrans **`Coffre Boss`**, **`Quêtes`**, **`Bonus 7j`**, le toggle **`Barre Boss`**, les ressorts **`spr`** (`Iris F8`), **`+250 $`**, **`Combo x5`** (`Vide`), **`Secousse Boss`** (`RbxCameraShaker`), **`Guides`** et **`Effets reduits`**.
