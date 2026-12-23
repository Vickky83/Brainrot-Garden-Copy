# Walkthrough — Vrai ORGAN LAB & Finition Globale UI/VFX

## 1. Résumé des changements réalisés

### A. Restauration & Polissage du vrai `ORGAN LAB`
- **Côté Luau — [`MachineUI.luau`](../../src/client/modules/MachineUI.luau) & [`MachineUIGenesFusionTabs.luau`](../../src/client/modules/MachineUIGenesFusionTabs.luau) :**
  - Migration de `playScaleBounce` sur les ressorts `spr` (`PetSimMenuTheme.SpringTarget` / `SpringStop`), avec arrêt propre dans `resetLabJuiceOverlays()`.
  - Protection complète des flashs/auras (`flashGraftSuccess`, `pulseLabBorderAndCard`) derrière `PetSimMenuTheme.IsReducedMotion()`.
  - Déclenchement de `VFXCore.TriggerPresetShake` (`"Explosion"` sur fusion hybride, `"SmallHit"` sur greffe) + suivi `ClientUIStore.SetLastShakePreset` dans `playLabAnimation`.
  - Activation de `enableHover = true` (survol ressort desktop `1.028×`) sur la liste de plantes (`LeftPlantsCol`), les 6 slots organes radiaux (`Coiffe`, `Pétales`, `Tige`, `Bras`, `Cœur`, `Racines`), la banque de gènes et les cartes `Parent A` / `Parent B` de l'onglet **`Fusion ???`**.
  - Nettoyage des emojis bruts dans les boutons/libellés (`Éclater`/`Assembler`, `Nom`, `Recycler +35 $`, `BON -50% CASH`, `Banque de Gènes`).
- **Côté Simulateur — [`brainrot_garden_ui_simulator.html`](brainrot_garden_ui_simulator.html) :**
  - Refonte intégrale de l'écran `ORGAN LAB` fidèle à `MachineUI.luau` : ruban cyan **"ORGAN LAB"**, 2 pilules ressources, **3 onglets fonctionnels (`Greffer`, `Gènes`, `Fusion ???`)**, colonne gauche de cartes horizontales (`Fav` / `Nom` / `Recycler`), scène sunburst centrale, **6 organes radiaux + 6 connecteurs pointillés SVG blanc/or**, vue **`Éclater` / `360°`**, **Popover Donneur** complet (`Stock Bio-Lab` lisible), barre comparative `Champi → Tralalero • DPS 245 -> 320 (+31%)`, badge `BON -50% CASH` et flash de greffe + `RbxCameraShaker`.
  - Ajout des écrans **`Coffre Boss` (1 parmi 3)**, **`Quêtes`**, **`Bonus 7j`** et toggle **`Barre Boss`** sur le HUD, toujours avec **`EMOJI_HITS=0`**.

### B. Finition Pet Sim 99, `spr`, QHD & Gameplay réel → `Vide` / `RbxCameraShaker`
- **[`BossUI.luau`](../../src/client/modules/BossUI.luau) :** migration complète de `BossChestPanel` en **Pet Sim 99** (`ApplyPanelFrame`, ruban `Gold` + feuilles, cuve `ApplyInsetTray`, 3 cartes `ApplyCardStyle` avec `enableHover = true`, boutons `ApplyChunkyButton("Green")`), ouverture ressort `AnimateModalOpen` / `SpringStop`, `MaxSize` QHD (`1040×540`), barre PV Boss animée via `SpringTarget`, secousse `"BossArrival"` à l'apparition et suppression des emojis bruts.
- **[`LeaderboardUI.luau`](../../src/client/modules/LeaderboardUI.luau) & [`SettingsUI.luau`](../../src/client/modules/SettingsUI.luau) :** `CloseButton` tactile (`36` ultra-compact / `44` iPhone / `40` desktop) et `MaxSize` adaptatif PC 27" QHD (`920×660` et `820×680`).
- **[`WavePreviewUI.luau`](../../src/client/modules/WavePreviewUI.luau) :** `WavePreviewAnimScale` (`AnimatePopoverOpen` / `SpringStop`) et `MaxSize` QHD (`520×380`).
- **[`ShopUI.luau`](../../src/client/modules/ShopUI.luau) :** `enableHover = true` sur les 6 cartes et minuteur de réassort migré vers `Packages/Timer` (`Timer.new(0.5)`, repli `task.spawn` protégé).
- **[`VisualFXController.luau`](../../src/client/modules/VisualFXController.luau) :** ajout de `BannerAnimScale` (`spr` `0.94 → 1.0`, sortie rapide `0.18s Quad Out` conservée).
- **[`VFXManager.luau`](../../src/client/modules/VFXManager.luau) :** tracker de série combat glissant `3.0 s` (`Crit` / `X` / `D`) qui déclenche automatiquement `ClientUIStore.TriggerCombo` dès `3` coups pour allumer **`VideComboHud`** en vrai gameplay.
- **[`VFXZombieStatus.luau`](../../src/client/modules/VFXZombieStatus.luau) & [`VFXAbilities.luau`](../../src/client/modules/VFXAbilities.luau) :** routage vers `VFXCore.TriggerPresetShake` (`"BossArrival"`, `"BossStomp"`, `"Explosion"`) + mise à jour `ClientUIStore.SetLastShakePreset`.

## 2. Vérifications exécutées

| Contrôle | Résultat |
|---|---|
| `stylua --check` (12 fichiers client modifiés, hors `Packages/**`) | **`STYLUA=OK`** |
| `selene src/` | **`0 errors, 0 warnings, 0 parse errors`** |
| `python3 tests/simulate_ui_audit.py` (étendu aux 7 nouveaux modules) | **`Packages vendored : 12/12`**, **`0 BLOQUANTS, 0 AVERTISSEMENTS`**, code sortie `0` |
| Contrôle Unicode emoji sur `brainrot_garden_ui_simulator.html` | **`EMOJI_HITS=0`** |
| Captures Playwright Chrome | **13/13 PNGs `[OK]`**, 0 erreur JS, inspectés visuellement |

## 3. Galerie finale — iPhone 17 Pro Max (`956×440 @2x`)

![iPhone 17 Pro Max — HUD Après (transparent, LeftNav horizontal hors joystick, Barre Boss + Combo Vide x5)](renders/render_iphone17pm_hud_after.jpg)

![iPhone 17 Pro Max — Vrai ORGAN LAB (3 onglets, 6 organes radiaux, connecteurs pointillés, Champi -> Tralalero)](renders/render_iphone17pm_labo_after.jpg)

![iPhone 17 Pro Max — ORGAN LAB Popover Donneur (Stock Bio-Lab complet, zéro clipping)](renders/render_iphone17pm_labo_donor.jpg)

![iPhone 17 Pro Max — Coffre de Boss Pet Sim 99 (1 graine parmi 3)](renders/render_iphone17pm_bosschest_after.jpg)

![iPhone 17 Pro Max — Boutique Après](renders/render_iphone17pm_shop_after.jpg)

## 4. Galerie finale — PC 27" QHD (`2560×1440 @1x`)

![PC 27" QHD — HUD Après (1.24x, Barre Boss + Combo Vide x5)](renders/render_pc27_hud_after.jpg)

![PC 27" QHD — Vrai ORGAN LAB (6 organes radiaux, connecteurs, Synergie Cyber-Epines)](renders/render_pc27_labo_after.jpg)

![PC 27" QHD — ORGAN LAB onglet Fusion ??? (Parent A × Parent B + Recette Secrète)](renders/render_pc27_labo_fusion.jpg)

![PC 27" QHD — Coffre de Boss Pet Sim 99 (1 graine parmi 3)](renders/render_pc27_bosschest_after.jpg)

![PC 27" QHD — Inspecteur Dev Iris F8 sous MiniCompass](renders/render_pc27_iris_after.jpg)
