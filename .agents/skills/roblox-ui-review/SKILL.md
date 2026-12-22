---
name: roblox-ui-review
description: Strict Roblox UI & motion audit skill adapted from emilkowalski/review-animations, jakubkrehel/interface-review, transitions-polish, interface-design, and RoDesigner roblox-ui-mobile. Use to audit any ScreenGui, HUD, menu, or Luau UI diff before shipping — checks mobile safe zones (Galaxy A06 705x280, iPhone 17 Pro, iPad), touch targets >=44px, anti-tofu, UIGradient text tint traps, motion easing/duration asymmetry, and outputs a Before/After/Why verdict table.
---

# Roblox UI & Motion Review — Audit Strict Mobile-First & Anti-AI-Slop

*Adapté pour Roblox & Brainrot Garden à partir de `emilkowalski/review-animations`, `jakubkrehel/interface-review`, `transitions.dev/transitions-polish`, `interface-design` et `RoDesignerAI/roblox-ui-mobile`.*

## 1. Posture d'Audit
Un écran ou une animation qui « fonctionne » mais qui paraît lent, chevauche le joystick mobile, coupe un bouton ou affiche un tofu (`▯`) est un **blocage**, pas une validation. Par défaut, signaler chaque défaut précis avec `fichier:ligne`.

## 2. Les 10 Standards Non-Négociables (Motion & Interaction)
1. **Mouvement justifié :** chaque tween répond à « pourquoi ça bouge ? » (cohérence spatiale, changement d'état, feedback, éviter une coupure brutale). Jamais d'animation purement décorative sur une action répétée 100×/session.
2. **Fréquence respectée :** raccourcis clavier / changement de slot hotbar = instantané (ou `<= 0.12 s`). Jamais de délai artificiel avant une fermeture.
3. **Easing réactif :** jamais `Enum.EasingDirection.In` seul sur l'UI (sensation de lag). Utiliser `Quart`/`Quad` **`Out`** pour entrées/sorties, `InOut` pour glissements sur écran, `Linear` pour barres/spinners continus.
4. **Durées calibrées (< 0.30 s en UI courante) :**
   - Press bouton : `0.10–0.14 s` (retour `0.14–0.18 s`).
   - Tooltip / Popover : `0.14–0.18 s` ouverture → `0.10–0.12 s` fermeture.
   - Modale / Menu : `0.20–0.28 s` ouverture → `0.14–0.18 s` fermeture.
   - Stagger rare : `0.04–0.06 s` par carte, **total `<= 0.30 s`** (sinon les derniers éléments paraissent en retard).
5. **Asymétrie ouverture / fermeture :** fermer est toujours plus rapide et plus discret qu'ouvrir ; ne jamais faire rebondir une fermeture (`Back` interdit à la fermeture).
6. **Origine & échelle réalistes :** jamais d'apparition UI depuis `UIScale = 0` (sauf célébration/loot rare) — partir de `0.95–0.98`. Un popover s'ouvre depuis son déclencheur (`AnchorPoint`), une modale reste centrée.
7. **Interruptibilité & nettoyage :** annuler le tween précédent avant d'en lancer un nouveau (ou utiliser un ressort amorti `spr`) et tout nettoyer via `Trove`.
8. **Performance UI :** ne pas tweeter `Size` d'enfants dans un gros `UIListLayout` / `UIGridLayout` à chaque frame ; limiter les `CanvasGroup` simultanés sur mobile (mémoire texture).
9. **Tactile & effets réduits :** `MouseEnter`/`MouseLeave` protégés par `UserInputService.MouseEnabled` (pas de hover collant sur téléphone), bouton désactivé immobile, et mode « Effets réduits » (`SettingsUI`/`JuiceConfig`) respecté.
10. **Cohésion Brainrot Garden :** HUD principal flottant transparent (`HudLayoutController.luau`) ; menus en style *Pet Simulator 99 / TDAH-Pro* (`PetSimMenuTheme.luau`).

## 3. Audit Mobile-First Roblox Studio (Zones Réservées Mesurées)
Tester obligatoirement dans le **Device Simulator** en mode **Play** (jamais Edit seul, car Edit n'affiche pas la barre supérieure de `58 px`) :
- **Appareils obligatoires :**
  1. **Samsung Galaxy A06 (`800×360`, safe frame `705×280`)** — plus petit cadre courant ; concevoir ici d'abord.
  2. **iPhone 17 Pro** — encoches latérales (`~62 px` de chaque côté).
  3. **iPad 10th Gen** — contrôles tactiles agrandis `1.7×` (vérifier qu'aucun bouton ne passe sous le bouton Saut).
  4. **Desktop `1920×1080`** — vérifie le chat et la PlayerList en haut.
- **Zone du joystick tactile (`DynamicThumbstickFrame`) :** 40 % gauche × 2/3 bas du safe frame.
  - Les compteurs passifs (`TextLabel`/`Frame` avec `Active = false`) ne bloquent pas le joystick.
  - Tout `GuiButton` ou `Active = true` dans cette zone bloque le pouce → réserver au strict minimum (colonne bord gauche ou bande haute), **jamais** d'action destructive ou d'achat en 1 tap dans cette zone.
- **Zone bouton Saut :** `70 px` sur téléphone (`25 px` droite, `20 px` bas) et `120 px` sur tablette → positionner les boutons d'action par rapport au `JumpButton` ou respecter une marge sûre.
- **Densité maximale :** toujours capturer l'état le plus chargé (gros montants `BrainCash`, toutes les icônes HUD actives, inventaire plein, panneau ouvert, toasts visibles).

## 4. Déclencheurs de Blocage Immédiat (Flag on Sight)
Signaler immédiatement en **Blocage** si un seul de ces points apparaît :
- Caractère Unicode tofu (`▯` : `✦`, `🎲`, `▸`, etc.) visible ou non vérifié dans la police.
- `UIGradient` posé directement sur un `TextButton` qui teinte le texte au lieu de passer par `PetSimMenuTheme` (`__PetSimAutoLabel`).
- Bouton CTA principal ou bouton fermer `X` coupé ou à moins de `12 px` du bord.
- Cible tactile `< 44×44 px` ou texte `< 12 px` sur Galaxy A06.
- `TextTruncate.AtEnd` sur un compteur numérique court sous `UIScale < 1`.
- `UIPadding` / `UIListLayout` / `UIGridLayout` posé directement sur un conteneur skinné (`PetSimMenuTheme` / `UISkinHelper`) au lieu d'un enfant `Content`.
- Boîte grise/opaque ajoutée derrière le HUD principal flottant.
- `Enum.EasingDirection.In` sur une transition UI ou `UIScale = 0` sur une modale/menu standard.
- `TweenService:Create` / connexions sans nettoyage `Trove`.
- Éléments côte à côte sur une ligne de HUD décalés en Y de `2–12 px` involontairement.

## 5. Format de Rapport Obligatoire
1. **Périmètre & Vérification :** lister les fichiers/surfaces inspectés et indiquer explicitement ce qui a été vérifié visuellement par `screen_capture` vs `Non vérifié (code uniquement)`.
2. **Tableau des constats (1 ligne = 1 défaut) :**

| Avant (`fichier:ligne`) | Après | Pourquoi |
|---|---|---|
| `TweenInfo.new(0.35, Quad, In)` | `TweenInfo.new(0.15, Quad, Out)` | Fermeture de modale trop lente et `In` donne une sensation de lag |
| `UIScale = 0` à l'ouverture | `UIScale = 0.96` + fade scrim | Rien n'apparaît du néant ; évite l'effet zoom excessif |
| `TextButton` + `UIGradient` direct | `PetSimMenuTheme.CreateChunkyButton` | Évite que le dégradé ne teinte le texte en Roblox |

3. **Verdict explicite :** **Bloqué** (si au moins 1 déclencheur de blocage ou régression de ressenti/mobile) ou **Approuvé**.
