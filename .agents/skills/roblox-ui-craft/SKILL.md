---
name: roblox-ui-craft
description: Anti-AI-slop UI craft and visual hierarchy adapted for Roblox Luau and Brainrot Garden (1 focal point per screen, 60/30/10 palette, 4 text levels, concentric UICorner radii, optical alignment, PetSimMenuTheme/UIHelpers reuse, tabular counters, tintable ImageColor3 icons, empty/error/destructive states). Use before creating or redesigning any ScreenGui, HUD element, modal, shop, card, or menu.
---

# Roblox UI Craft — Anti-AI-Slop & Design Engineering (Adapté Luau)

*Adapté pour Roblox & Brainrot Garden à partir des standards design-engineering (`interface-design`, `jakubkrehel/better-ui`, `ibelick/ui-skills` et les librairies UI anti-slop).*

## 1. Règle Zéro : Ne pas produire d'« AI Slop » Roblox
Un écran Roblox généré par défaut se reconnaît immédiatement : boîtes grises génériques empilées, même taille de texte partout, 5 couleurs criardes sans hiérarchie, boutons tous identiques, icônes improvisées avec des `Frame` ou emojis tofu (`▯`).

**Avant d'écrire une seule ligne de Luau UI**, formuler ce brief rapide :
1. **Intention :** quel joueur (souvent sur téléphone 800×360 en pleine vague), quelle action précise, quel ressenti ?
2. **Point focal unique :** quel est **l'unique élément dominant** de cet écran (ex. bouton `GREFFER`, vitrine Mythique, bouton `▶ Vague`) ? Tout le reste est volontairement subordonné.
3. **Réutilisation existante :** vérifier ce qui existe déjà dans `src/client/modules/` avant d'inventer un style :
   - Menus & fenêtres : **`PetSimMenuTheme.luau`** (Mix A + touches B & C),
   - Helpers & skins débranchables : **`UIHelpers.luau`**, **`UISkinHelper.luau`**, **`UIThemeAssets.luau`**,
   - Composants dédiés : **`GW2Components.luau`**, **`OrganViewportPreview.luau`**.

## 2. Séparation Stricte HUD vs Menus (DA Verrouillée Brainrot Garden)
- **HUD principal (`HudLayoutController.luau`) :** **100 % flottant et transparent**. Jamais de panneau gris ou cadre opaque derrière `TopBar`, `Labo Prêt / Shop / Bonus`, `☰ Menu`, `HotbarDock`, `MiniCompass` ou la météo. Seul le CTA d'action principal bas-droite (`▶ Vague` / `Coup de Jus`) reste plein.
- **Menus & fenêtres (`PetSimMenuTheme.luau`) :**
  - Corps de fenêtre crème chaud → bleu-ciel doux (`#FFFCF0` → `#F4F9FF`, jamais `#FFFFFF` pur ni gris acier sombre).
  - Cuves intérieures pastel (`#E5F2FF`), contours cartoon bleu marine (`#101E34`), encres sombres très lisibles (`#15243A` / `#3A4E6A`).
  - Règle **60 / 30 / 10** : 60 % surfaces claires apaisantes, 30 % structure/cuves/contours, 10 % couleur d'accent (action verte, or actif/récompense, cyan secondaire, rouge fermer/danger). **Une couleur vive non motivée est du bruit visuel.**

## 3. Hiérarchie Visuelle & Typographie Roblox
Le poids, la couleur et l'espace créent plus de hiérarchie que la taille seule :
- **4 niveaux de texte obligatoires** (jamais seulement 2) :
  1. **Titre / Valeur héro** : `GothamBlack` / `FredokaOne`, encre primaire `#15243A` (ou blanc pur contouré sur ruban/bouton 3D via `__PetSimAutoLabel`).
  2. **Corps / Libellé principal** : `GothamBold`, encre `#15243A`.
  3. **Sous-texte / Description** : `GothamMedium`, encre secondaire `#3A4E6A`.
  4. **Méta / Désactivé** : `Gotham`, contraste atténué mais toujours lisible (`>= 12 px` sur mobile).
- **Test du clignement d'yeux (Squint Test) :** en plissant les yeux sur la capture Studio, on doit distinguer instantanément : Titre → Action principale → Cartes → Méta.
- **Compteurs numériques sans saut (`BrainCash`, timers, vagues, dégâts) :**
  - Utiliser une largeur réservée fixe (ou police à chiffres stables) et aligner correctement (`TextXAlignment.Right` ou centré dans une pilule) pour éviter que le HUD ne « tremble » à chaque gain.
  - **Interdit :** `TextTruncate.AtEnd` sur des compteurs courts soumis à `UIScale < 1` (bug moteur Roblox sur mobile).
- **Zéro Tofu (`▯`) :** interdire `✦`, `🎲`, `▸`, `⚡` non vérifiés dans la police cible. Utiliser des `Frame` géométriques propres ou des icônes PNG/ImageLabel vérifiées par `screen_capture`.

## 4. Géométrie, Rayons Concentriques & Alignement Optique
- **Rayons `UICorner` concentriques :** quand une carte interne est entourée par un panneau parent avec un `UIPadding` uniforme :
  `outerRadius = innerRadius + padding`
  *(Exemple : carte interne `CornerRadius = 10 px` + padding `8 px` → conteneur parent `18 px` ; au-delà de `24 px` de padding, les surfaces sont indépendantes).*
- **Grille d'espacement stricte :** multiples de **4 px** (`4, 8, 12, 16, 24`) — jamais de valeurs arbitraires (`7 px`, `13 px`, `19 px`).
- **Rythme spatial :** grouper serré ce qui va ensemble (`4–8 px`), mettre de l'air entre les groupes (`16–24 px`). Privilégier l'espace et le changement de teinte avant d'empiler des lignes séparatrices.
- **Alignement optique :**
  - Un triangle Play (`▶`) est décalé de `+1` à `+2 px` vers sa pointe pour paraître centré.
  - Dans un bouton `[Icône + Texte]`, réduire légèrement le padding côté icône (`-2 px`) pour équilibrer visuellement.
  - Sur une ligne de HUD, tous les éléments côte à côte partagent **une seule ligne centrale Y** (un décalage involontaire de 4–12 px paraît immédiatement cassé).
- **Conteneur skinné ≠ Conteneur de layout :** ne jamais poser `UIPadding`, `UIListLayout` ou `UIGridLayout` directement sur un conteneur habillé par `PetSimMenuTheme` ou `UISkinHelper` — toujours créer un enfant `Content`.

## 5. Icônes, États & Robustesse Fonctionnelle
- **Icônes PNG monochromes tintables :** privilégier des PNG blancs transparents recolorés dynamiquement via `ImageColor3` et `ImageTransparency` selon l'état (normal / actif / désactivé), plutôt que de dupliquer 3 assets par icône. Ne jamais dessiner d'icônes complexes en bricolant des `Frame` et traits.
- **Ne jamais communiquer un statut par la couleur seule :** associer toujours couleur + icône/forme + texte court (ex. `Verrouillé`, `Prêt`, `Équipé`, `Manque 250`).
- **Tous les états doivent exister :**
  - **Vide (*Empty state*) :** message clair + CTA utile (ex. « Aucun hybride greffé — Ouvrir le Labo »).
  - **Désactivé (*Disabled*) :** opacité réduite, pas d'animation de pression, raison visible (ex. coût en rouge ou cadenas).
  - **Destructif (supprimer, réinitialiser, sacrifier un organe) :** toujours une confirmation explicite avec bouton rouge clairement libellé.
  - **Boutons 3D dodus (`PetSimMenuTheme`) :** ne jamais poser un `UIGradient` directement sur un `TextButton` contenant du texte (Roblox teinte aussi `.Text`) — passer par `PetSimMenuTheme.CreateChunkyButton` / `ApplyChunkyButton` (`__PetSimAutoLabel`).
- **Scroll propre :** sur les `ScrollingFrame` de boutique/codex/inventaire, prévoir un léger dépassement visible (*scroll peek*) pour que le joueur voie immédiatement qu'on peut scroller, et ne jamais couper les ombres/contours (`ClipsDescendants` uniquement sur la zone de liste interne avec padding suffisant).
