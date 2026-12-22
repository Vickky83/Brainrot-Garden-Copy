---
name: roblox-combat-systems
description: Curated reference guide for the 12 proven open-source Roblox Luau libraries (FastCast2, Chickynoid, spr, RbxCameraShaker, RbxUtil/Trove, Charm, Zap, SimplePath, Lapis, Vide, Iris, Jest Roblox) mapped to Brainrot Garden's existing architecture so agents reuse what is already in src/ and adopt the right pattern without bloat or duplication.
---

# Roblox Open-Source Systems — Guide d'Intégration Brainrot Garden

Ce skill cartographie les **12 librairies open-source Roblox de référence** face à l'architecture existante de **Brainrot Garden** (`src/server/`, `src/client/modules/`, `src/shared/`) pour éviter toute duplication inutile et choisir le bon outil selon le besoin.

## 1. Règle Anti-Duplication (Vérifier `src/` d'abord)
Avant d'ajouter une dépendance externe, vérifier si **Brainrot Garden** possède déjà le module :
- **Nettoyage mémoire :** `src/shared/Trove.luau` est **déjà intégré** (issu de `Sleitnick/RbxUtil`). Ne pas installer un second janitor/maid.
- **Sauvegardes joueur :** `src/server/ProfileStore.luau` gère déjà le *session locking* et les sauvegardes DataStore. Ne pas migrer vers `Lapis` sans décision d'architecture explicite.
- **Batching VFX combat :** `src/server/CombatVFXBatcher.luau` + `UnreliableRemoteEvent` (proximité `<= 95 studs`, micro-batch `~0.06 s`) gèrent déjà le budget `< 2 Ko/s`.
- **Juice & presets :** `src/shared/JuiceConfig.luau` (Mode B Niveau 4 verrouillé) + `src/client/modules/JuiceSwitcherUI.luau`.

## 2. Matrice des 12 Librairies Roblox Open-Source

### Combat & Game Feel
| Librairie | Dépôt | Rôle exact | Usage recommandé dans Brainrot Garden |
|---|---|---|---|
| **FastCast2** | `weenachuangkud/FastCast2` | Simulation de milliers de projectiles (raycast, blockcast, spherecast, Parallel Luau) sans physique répliquée | Pertinent si le mode **Arène / PvP** ou des projectiles rapides haute densité dépassent la simulation simple actuelle de `CombatEngine.luau`. |
| **Chickynoid** | `easy-games/chickynoid` | Contrôleur de personnage *server-authoritative* avec *lag compensation* (anti-fly / anti-teleport) | **Trop lourd** pour un tower-defense / jardin classique ; utile uniquement si un mode FPS/action compétitif dédié exige une autorité serveur stricte sur les déplacements. |
| **spr** | `fraktality/spr` | Ressorts physiques en 1 ligne sur toute propriété Roblox (`frequency`, `dampingRatio`) | **Excellent ajout léger** (1 seul `ModuleScript` autonome) pour des transitions UI interruptibles (`roblox-ui-motion`) et du *juice* de HUD/cartes/boutons. |
| **RbxCameraShaker** | `Sleitnick/RbxCameraShaker` | Secousses de caméra modulaires avec presets (Explosion, Impact, Earthquake) | Utile pour unifier les *camera kicks* (Boss, BombaBrainrot, Coup de Jus) avec règle **combinaison par `max` (jamais par somme)** + coupe-circuit dans `SettingsUI` (« Effets réduits »). |

### Multijoueur, Réseau & État
| Librairie | Dépôt | Rôle exact | Usage recommandé dans Brainrot Garden |
|---|---|---|---|
| **RbxUtil** | `Sleitnick/RbxUtil` | Petits modules utilitaires (`Trove`, `Signal`, `Timer`, `Comm`, `Option`) | `Trove.luau` est déjà utilisé ; piocher ponctuellement un micro-module (`Signal` / `Timer`) si nécessaire, jamais Knit. |
| **Charm** | `littensy/charm` | État réactif synchronisé serveur → clients (statut de manche, timers, inventaires) | Bon modèle pour synchroniser proprement l'état partagé du futur mode **Duel 3 min (V1.0B)** ou simplifier les mises à jour HUD. |
| **Zap** | `red-blox/zap` | Compilateur réseau compactant les paquets dans des `buffer` Luau + validation stricte | Très pertinent si le trafic réseau multijoueur (20 joueurs + Duel) approche la limite `< 2 Ko/s` ou pour fiabiliser les schémas de `RemoteEvent`. |

### NPCs & Données Joueur
| Librairie | Dépôt | Rôle exact | Usage recommandé dans Brainrot Garden |
|---|---|---|---|
| **SimplePath** | `ahmicy/simplepath` | Wrapper léger sur `PathfindingService` pour NPCs | Utile uniquement pour des NPCs à navigation libre (hub, événements, bots d'arène) ; les zombies en couloirs de `CombatEngine` n'ont pas besoin de pathfinding coûteux. |
| **Lapis** | `nezuo/lapis` | DataStore avec *session locking*, validation et auto-save | Référence solide, mais **ne pas dupliquer** `src/server/ProfileStore.luau` déjà en production. |

### UI & Tests Automatisés
| Librairie | Dépôt | Rôle exact | Usage recommandé dans Brainrot Garden |
|---|---|---|---|
| **Vide** | `centau/vide` | Framework UI réactif en Luau fortement typé | Utile pour de nouveaux sous-écrans complexes très réactifs ; respecter impérativement la DA `PetSimMenuTheme.luau` et ne pas réécrire les écrans existants sans raison. |
| **Iris** | `SirMallard/Iris` | Fenêtres de debug et tuning temps réel (style Dear ImGui) | **Très pratique en dev Studio** (tuning VFX, spawn de vagues, équilibrage économie/dégâts) — toujours conditionné à `RunService:IsStudio()` ou whitelist admin serveur. |
| **Jest Roblox** | `Roblox/jest-roblox` | Portage officiel de Jest pour tests unitaires Luau (Studio & Open Cloud CI) | Idéal pour renforcer `tests/` (`EconomySimulator`, `GeneticsSystem`, `CombatSimulation`, invariants de sécurité serveur). |

## 3. Règles d'Intégration Sécurisée
1. Tout module importé ou inspiré doit respecter `--!strict` (ou être isolé dans un dossier tiers si externe), passer `selene src/` (`0` erreur) et être formaté si édité (`stylua`).
2. Côté client, les outils de debug (`Iris`) ne doivent **jamais** exposer d'actions serveur sans garde admin/Studio côté serveur.
3. Les effets visuels de combat (`FastCast2`, `RbxCameraShaker`) doivent toujours respecter le filtrage de proximité `<= 95` studs, `UnreliableRemoteEvent` et le réglage « Effets réduits ».
