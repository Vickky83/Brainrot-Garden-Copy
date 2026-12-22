---
name: roblox-ui-motion
description: Design-engineered UI motion and micro-interactions adapted for Roblox Luau (TweenService, UIScale, Trove cleanup, spring physics inspired by spr, duration/easing decision framework, interruptible transitions, touch-safe hover gating, reduced-effects guard, and Transitions.dev recipes ported to Roblox). Use whenever adding or refining UI animations, transitions, popups, tabs, counters, or tactile button feedback.
---

# Roblox UI Motion — Micro-Interactions & Ressorts Luau

*Adapté pour Roblox & Brainrot Garden à partir de `emilkowalski/skills`, `jakubkrehel/better-motion`, `transitions.dev` et `fraktality/spr`.*

## 1. Framework de Décision : Faut-il animer ?
Avant d'écrire un `TweenService:Create`, répondre à ces 2 questions :

| Fréquence d'usage par session | Décision |
|---|---|
| **Très fréquente** (raccourcis clavier, switch de slot hotbar `1–9`, changement d'onglet interne) | **Instantané** ou micro-transition `<= 0.12 s` (seul l'indicateur d'onglet peut glisser). Ne jamais ralentir le joueur. |
| **Fréquente** (clic bouton, survol PC, compteur `BrainCash`) | Feedback court et sec (`0.08–0.16 s`), interruptible. |
| **Occasionnelle** (ouverture de modale Boutique/Labo/Codex, toast, popover) | Animation standard soignée (`0.18–0.28 s` entrée, sortie plus courte). |
| **Rare / Célébration** (nouvel hybride Mythique, Boss vaincu, récompense journalière, Coup de Jus) | Animation expressive autorisée (conforme `JuiceConfig.luau` Mode B Niveau 4 + `docs/CHARTE_JUICE_VFX_ANIMATIONS.md`). |

**Règle d'or :** chaque changement d'état animé doit aussi avoir un indice statique clair (couleur, icône ou libellé). Le mouvement n'est jamais le seul signal.

## 2. Durées & Courbes Exactes (Roblox `TweenService` & Ressorts)
- **Jamais `Enum.EasingDirection.In` seul pour l'UI :** `In` démarre lentement et donne une sensation de lag au moment exact où le joueur observe le résultat.
  - **Entrées & sorties UI :** `Enum.EasingStyle.Quart` ou `Quint` / `Quad` avec **`Enum.EasingDirection.Out`** (ou `Back Out` très léger pour un bouton dodu).
  - **Déplacements sur l'écran (indicateur d'onglet, tiroir) :** `Enum.EasingStyle.Quad` / `Quart` en **`Enum.EasingDirection.InOut`** ou ressort critique (`dampingRatio = 1`).
  - **Boucles continues (barre de progression, spinner) :** `Enum.EasingStyle.Linear`.
- **Sorties toujours plus courtes et plus discrètes que les entrées :**

| Élément Roblox | Entrée | Sortie | Échelle (`UIScale`) |
|---|---|---|---|
| **Press bouton (`MouseButton1Down`)** | `0.10–0.14 s` (`Quad Out`) | `0.14–0.18 s` (`Back Out` léger) | `1 → 0.96 → 1` |
| **Tooltip / Popover (`MachineUIDonorPopover`)** | `0.14–0.18 s` (`Quart Out`) | `0.10–0.12 s` (`Quad Out`) | `0.95 → 1` (depuis l'ancre du bouton) |
| **Modale / Panneau (`ShopUI`, `MachineUI`)** | `0.20–0.28 s` (`Quart Out` / ressort) | `0.14–0.18 s` (`Quad Out`) | `0.96 → 1` (jamais `0 → 1` sauf loot !) |
| **Toast / Bannière récompense** | `0.22–0.28 s` (`Quart Out`) | `0.16–0.20 s` (`Quad Out`) | Translation `±16 px` + fade |
| **Stagger rare (cartes d'ouverture)** | `0.04–0.06 s` d'écart max (max 6 éléments) | Instantané / ensemble | Translation `+10 px` + fade |

## 3. Recettes Luau Prêtes à l'Emploi (Adaptées de `transitions.dev` & Emil Kowalski)

### A. Bouton Tactile & Hover Sécurisé Mobile (jamais de hover collant sur téléphone)
- Sur tactile (`UserInputService.TouchEnabled and not UserInputService.MouseEnabled`), **désactiver les effets `MouseEnter`/`MouseLeave`** qui restent bloqués après un tap.
- Un bouton **désactivé** (`Active == false` ou attribut `Disabled == true`) ne réagit jamais au press.
- Utiliser un `UIScale` dédié sur le bouton et annuler le tween précédent pour garantir l'**interruptibilité** :

```luau
--!strict
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

-- Micro-interaction tactile interruptible (press 0.96, hover PC uniquement)
local function bindButtonMotion(button: GuiButton, trove: any)
	local uiScale = button:FindFirstChildOfClass("UIScale") or Instance.new("UIScale")
	uiScale.Parent = button

	local currentTween: Tween? = nil
	local function animateScale(target: number, duration: number, style: Enum.EasingStyle)
		if currentTween then
			currentTween:Cancel()
		end
		local tween = TweenService:Create(
			uiScale,
			TweenInfo.new(duration, style, Enum.EasingDirection.Out),
			{ Scale = target }
		)
		currentTween = tween
		tween:Play()
	end

	trove:Add(function()
		if currentTween then
			currentTween:Cancel()
		end
	end)

	trove:Connect(button.MouseButton1Down, function()
		if not button.Active or button:GetAttribute("Disabled") then
			return
		end
		animateScale(0.96, 0.10, Enum.EasingStyle.Quad)
	end)

	trove:Connect(button.MouseButton1Up, function()
		if not button.Active or button:GetAttribute("Disabled") then
			return
		end
		animateScale(1.0, 0.16, Enum.EasingStyle.Back)
	end)

	trove:Connect(button.MouseLeave, function()
		animateScale(1.0, 0.14, Enum.EasingStyle.Quad)
	end)

	-- Hover uniquement si pointeur souris disponible
	if UserInputService.MouseEnabled then
		trove:Connect(button.MouseEnter, function()
			if not button.Active or button:GetAttribute("Disabled") then
				return
			end
			animateScale(1.03, 0.14, Enum.EasingStyle.Quad)
		end)
	end
end
```

### B. Entrée / Sortie de Modale (Jamais `scale = 0`, sortie plus rapide)
- Ouvrir depuis `UIScale = 0.96` + `GroupTransparency = 1` (via `CanvasGroup` si disponible et compatible mobile, sinon opacité du scrim + `UIScale` `0.96 → 1` en `0.22 s Quart Out`).
- Fermer vers `UIScale = 0.98` en `0.15 s Quad Out`, puis `Visible = false`.
- **Attention `CanvasGroup` sur Roblox :** limiter le nombre de `CanvasGroup` simultanés (budget mémoire texture mobile) ; pour un grand menu complet, préférer animer `UIScale` + position légère (`+12 px → 0`) + scrim de fond (`BackgroundTransparency 1 → 0.45`).

### C. Popover Ancré à son Déclencheur
- Contrairement à une modale centrée (`AnchorPoint = 0.5, 0.5`), un popover (`MachineUIDonorPopover`, tooltip) s'ouvre **depuis le côté de son bouton déclencheur** en calant `AnchorPoint` vers le déclencheur (ex. `0.5, 1` s'il s'ouvre au-dessus) avec `UIScale 0.94 → 1` en `0.16 s Quart Out`.

### D. Shake d'Erreur Horizontal (Achat impossible / Slot verrouillé)
- Séquence très courte (`3` oscillations amorties : `+6 px → -5 px → +3 px → 0`, total `~0.22 s`) + flash rapide de bordure/texte d'erreur qui revient à l'état normal automatiquement. Ne jamais secouer toute la caméra pour une erreur d'UI.

### E. Onglets Glissants & Compteurs Vivants
- **Onglets :** faire glisser une pilule active entre les onglets (`0.22 s Quart Out` ou ressort `dampingRatio = 1, frequency = 6`) ; le contenu de l'onglet bascule instantanément pour rester réactif.
- **Gain de ressource (`BrainCash`, `Organes`) :** micro-pop `UIScale 1 → 1.14 → 1` (`0.18 s`) + lissage progressif du chiffre affiché si la variation est importante (inspiré de `ola` / `spr`).

### F. Ressorts Physiques (`spr` Pattern) pour Mouvements Interruptibles
- Quand un élément peut être interrompu en plein vol (glisser-déposer, ouverture/fermeture rapide, suivi fluide d'indicateur), préférer un ressort harmonique amorti (style `fraktality/spr` : `dampingRatio = 1.0` sans rebond pour l'UI utilitaire, `0.72–0.85` pour du juice ludique) plutôt qu'un `TweenService` rigide qui redémarre à vélocité zéro.
- Ne jamais appliquer de ressort sur un simple changement de couleur ou de transparence (utiliser `Quad Out`).

## 4. Garde-Fous Performance, Accessibilité & Nettoyage
- **Nettoyage obligatoire via `Trove` :** chaque `Tween`, connexion `RenderStepped` et `task.delay` appartient au `Trove` du module UI → zéro fuite mémoire ni animation fantôme après fermeture.
- **Respect du réglage « Effets réduits » (`SettingsUI` / `JuiceConfig`) :** quand le joueur réduit les effets, désactiver les shakes, rebonds et translations amples et conserver uniquement un feedback minimal instantané ou un léger fondu.
- **Ne pas animer la mise en page chaque frame :** éviter de tweeter `Size` à l'intérieur d'un gros `UIListLayout` / `UIGridLayout` (provoque un recalcul de layout complet à 60 FPS). Animer `UIScale`, `Position` d'un enfant découplé ou `BackgroundColor3` / `ImageTransparency`.
- **Règle d'état initial :** au premier chargement du jeu, ne jamais rejouer des animations de transition d'état sur le HUD par défaut (éviter que tout « saute » à l'apparition).
