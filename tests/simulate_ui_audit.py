#!/usr/bin/env python3
"""
Simulateur et audit UI headless pour Brainrot Garden (Roblox / Luau).

Vérifie :
1. La géométrie responsive (safe-frame, UIScale, tailles tactiles effectives,
   collisions avec DynamicThumbstickFrame et JumpButton, proportions PC 27" QHD)
   sur Galaxy A06, iPhone 17 Pro Max, iPad 10th Gen, PC 27" FHD et PC 27" QHD.
2. Les règles statiques des 4 nouveaux skills Roblox :
   - roblox-ui
   - roblox-ui-craft (anti-AI slop, rayons concentriques, anti-tofu, UIGradient)
   - roblox-ui-motion (0.96 press, Quart Out 0.20-0.28s, sorties plus courtes, hover tactile, Effets réduits)
   - roblox-ui-review (cibles tactiles >= 44px, texte >= 12px, zone joystick, bornes QHD)

Retourne 0 si aucun blocage critique n'est détecté, 1 sinon.
"""

from __future__ import annotations

import os
import re
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Callable

ROOT = Path(__file__).resolve().parent.parent
SRC_CLIENT = ROOT / "src" / "client"
MODULES_DIR = SRC_CLIENT / "modules"


@dataclass
class DeviceSpec:
    name: str
    vp_x: int
    vp_y: int
    safe_x: int
    safe_y: int
    safe_w: int
    safe_h: int
    is_touch: bool
    jump_size: int = 0
    jump_right: int = 0
    jump_bottom: int = 0


DEVICES: list[DeviceSpec] = [
    DeviceSpec("Galaxy A06", 800, 360, 47, 58, 705, 280, True, jump_size=70, jump_right=25, jump_bottom=20),
    DeviceSpec("iPhone 17 Pro Max", 956, 440, 62, 58, 832, 361, True, jump_size=70, jump_right=25, jump_bottom=20),
    DeviceSpec("iPad 10th Gen", 1180, 820, 0, 58, 1180, 740, True, jump_size=120, jump_right=50, jump_bottom=90),
    DeviceSpec('PC 27" FHD', 1920, 1080, 0, 0, 1920, 1080, False),
    DeviceSpec('PC 27" QHD', 2560, 1440, 0, 0, 2560, 1440, False),
]


@dataclass
class Finding:
    severity: str  # "BLOCK" | "WARN"
    scope: str
    before: str
    fix: str
    why: str


def read_text(path: Path) -> str:
    return path.read_text(encoding="utf-8")


def strip_luau_comments(src: str) -> list[tuple[int, str]]:
    """Retourne les lignes (1-indexed) hors commentaires bloc --[[ ... ]] et --."""
    in_block = False
    out: list[tuple[int, str]] = []
    for idx, raw in enumerate(src.splitlines(), 1):
        line = raw
        if in_block:
            end_pos = line.find("]]")
            if end_pos == -1:
                continue
            line = line[end_pos + 2 :]
            in_block = False
        while "--[[" in line:
            start = line.find("--[[")
            end = line.find("]]", start + 4)
            if end != -1:
                line = line[:start] + line[end + 2 :]
            else:
                line = line[:start]
                in_block = True
                break
        if "--" in line:
            line = line.split("--", 1)[0]
        if line.strip():
            out.append((idx, line))
    return out


def extract_number(pattern: str, text: str, default: float | None = None) -> float | None:
    m = re.search(pattern, text)
    if not m:
        return default
    return float(m.group(1))


def audit_static_rules(findings: list[Finding]) -> None:
    pet_path = MODULES_DIR / "PetSimMenuTheme.luau"
    skin_path = MODULES_DIR / "UISkinHelper.luau"
    hud_path = MODULES_DIR / "HudLayoutController.luau"
    client_path = SRC_CLIENT / "GardenClient.client.luau"
    settings_path = MODULES_DIR / "SettingsUI.luau"
    steal_path = MODULES_DIR / "StealSeedUI.luau"
    gameover_path = MODULES_DIR / "GameOverUI.luau"
    popover_path = MODULES_DIR / "MachineUIDonorPopover.luau"
    vfx_path = MODULES_DIR / "VisualFXController.luau"

    pet = read_text(pet_path)
    skin = read_text(skin_path)
    hud = read_text(hud_path)
    client = read_text(client_path)
    settings = read_text(settings_path)
    steal = read_text(steal_path)
    gameover = read_text(gameover_path)
    popover = read_text(popover_path)
    vfx = read_text(vfx_path)

    # 1. Hover tactile & press 0.96 & ReducedMotion dans PetSimMenuTheme
    if "hasHoverPointer" not in pet or "MouseEnabled" not in pet:
        findings.append(
            Finding(
                "BLOCK",
                "PetSimMenuTheme.luau",
                "MouseEnter sans garde MouseEnabled / PreferredInput",
                "Ajouter hasHoverPointer() vérifiant MouseEnabled et PreferredInput ~= Touch",
                "Évite un état hover bloqué après un tap sur iPhone / Android.",
            )
        )
    if re.search(r"tweenButtonScale\([^)]*0\.94", pet):
        findings.append(
            Finding(
                "BLOCK",
                "PetSimMenuTheme.luau",
                "MouseButton1Down utilise scale 0.94 (Back)",
                "Passer à scale 0.96 en 0.10 s Quad Out",
                "Respecte la valeur exacte roblox-ui-motion (0.96 sans overshoot à l'enfoncement).",
            )
        )
    pet_code = "\n".join(line for _, line in strip_luau_comments(pet))
    if re.search(r"MouseButton1Up[\s\S]{0,180}1\.02", pet_code):
        findings.append(
            Finding(
                "BLOCK",
                "PetSimMenuTheme.luau",
                "MouseButton1Up reste bloqué à scale 1.02",
                "Toujours revenir à scale 1.0 en 0.16 s",
                "Évite un bouton qui reste grossi après relâchement tactile.",
            )
        )
    if "SetReducedMotion" not in pet or "IsReducedMotion" not in pet:
        findings.append(
            Finding(
                "BLOCK",
                "PetSimMenuTheme.luau",
                "Aucun support « Effets réduits » pour les animations UI",
                "Ajouter SetReducedMotion / IsReducedMotion et câbler SettingsUI",
                "Respecte l'accessibilité et le réglage Qualité VFX Léger.",
            )
        )
    if "SetReducedMotion" not in settings:
        findings.append(
            Finding(
                "BLOCK",
                "SettingsUI.luau",
                "vfxQuality == \"Leger\" ne réduit pas les animations UI",
                "Appeler PetSimMenuTheme.SetReducedMotion(s.vfxQuality == \"Leger\")",
                "Synchronise les micro-interactions UI avec le réglage joueur.",
            )
        )

    # 2. Hover tactile UISkinHelper & HudLayoutController
    if "MouseEnabled" not in skin or "PreferredInput" not in skin:
        findings.append(
            Finding(
                "BLOCK",
                "UISkinHelper.luau",
                "MouseEnter / MouseButton1Up non protégé sur tactile",
                "Gater MouseEnter par hasHoverPointer() et restaurer baseImageColor sur tactile",
                "Empêche les boutons 9-slice de rester éclaircis après un tap.",
            )
        )
    if "MouseEnabled" not in hud or "PreferredInput" not in hud:
        findings.append(
            Finding(
                "BLOCK",
                "HudLayoutController.luau",
                "MouseEnter de NextWaveButton non protégé sur tactile",
                "Gater MouseEnter par hasHoverPointer() and NextWaveButton.Active",
                "Empêche un survol collant sur mobile.",
            )
        )

    # 3. UIGradient direct sur TextButton avec texte visible (StealSeedUI)
    steal_code = "\n".join(line for _, line in strip_luau_comments(steal))
    if "ActionBtnLabel" not in steal_code and re.search(r"actionBtnGradient\.Enabled\s*=\s*true", steal_code):
        findings.append(
            Finding(
                "BLOCK",
                "StealSeedUI.luau",
                "UIGradient actif directement sur ActionButton (TextButton.Text)",
                "Déplacer le texte dans un TextLabel enfant ActionBtnLabel et vider ActionButton.Text",
                "En Roblox, un UIGradient sur TextButton teinte aussi son .Text.",
            )
        )

    # 4. TextTruncate.AtEnd sur costLabel (compteur court sous UIScale < 1)
    if re.search(r"costLabel\.TextTruncate\s*=\s*Enum\.TextTruncate\.AtEnd", hud):
        findings.append(
            Finding(
                "BLOCK",
                "HudLayoutController.luau:costLabel",
                "costLabel.TextTruncate = Enum.TextTruncate.AtEnd",
                "Passer à Enum.TextTruncate.None",
                "Bug moteur Roblox : tronque les prix courts sous UIScale < 1 sur mobile.",
            )
        )

    # 5. Tofu / glyphes suspects dans les chaînes UI non-commentaires
    tofu_pat = re.compile(r'["\'][^"\']*[◆★☆✓✦🎲▸▹►▻◇❖✕✖][^"\']*["\']')
    for path in sorted([SRC_CLIENT / "GardenClient.client.luau", *MODULES_DIR.glob("*.luau")]):
        for lineno, line in strip_luau_comments(read_text(path)):
            m = tofu_pat.search(line)
            if m:
                findings.append(
                    Finding(
                        "BLOCK",
                        f"{path.name}:{lineno}",
                        f"Glyphe suspect dans chaîne UI : {m.group(0)}",
                        "Remplacer par ASCII / libellé clair ou icône PNG / Frame géométrique",
                        "Zéro caractère Unicode tofu (▯) garanti dans Gotham sur mobile.",
                    )
                )

    # 6. Animations d'ouverture/fermeture modales, popover, GameOver, toasts/bannières
    if re.search(r"animScale\.Scale\s*=\s*0\.88", client):
        findings.append(
            Finding(
                "BLOCK",
                "GardenClient.client.luau",
                "Modales ouvrent depuis Scale 0.88 (Back Out 0.18s)",
                "Ouvrir depuis Scale 0.96 en 0.22s Quart Out (instantané si ReducedMotion)",
                "Évite un effet zoom exagéré sur les grandes fenêtres (roblox-ui-motion).",
            )
        )
    if re.search(r"playScaleBounce\([^)]*0\.88", popover):
        findings.append(
            Finding(
                "BLOCK",
                "MachineUIDonorPopover.luau",
                "Popover donneur ouvre depuis Scale 0.88 (Back Out)",
                "Ouvrir depuis Scale 0.95 en 0.18s Quart Out (respecter ReducedMotion)",
                "Les popovers suivent une échelle sobre 0.95 sans rebond agressif.",
            )
        )
    if re.search(r"TweenService:Create\(\s*Panel,\s*TweenInfo\.new\([^)]*\),\s*\{\s*Size\s*=", gameover):
        findings.append(
            Finding(
                "BLOCK",
                "GameOverUI.luau",
                "Anime Panel.Size au lieu de UIScale",
                "Animer un UIScale dédié (0.96 → 1.0, 0.24s Quart Out) + fade Backdrop",
                "Évite le recalcul de layout chaque frame à l'ouverture de GameOver.",
            )
        )
    if "MaxSize" not in gameover:
        findings.append(
            Finding(
                "BLOCK",
                "GameOverUI.luau",
                "GameOverPanel sans UISizeConstraint.MaxSize",
                "Ajouter UISizeConstraint (Min 320×260, Max 1020×700)",
                "Sur PC 27\" QHD (2560×1440), 0.80×0.84 produit un panneau géant 2048×1210 px.",
            )
        )
    if re.search(r"TweenService:Create\(toast,\s*TweenInfo\.new\(0\.35", vfx):
        findings.append(
            Finding(
                "BLOCK",
                "VisualFXController.luau:showToast",
                "Sortie toast lente (0.35s) sans animation d'entrée",
                "Entrée douce +10px→0 (0.20s Quart Out) et sortie courte 0.16s Quad Out",
                "Les sorties doivent toujours être plus courtes que les entrées.",
            )
        )
    if re.search(r"TweenService:Create\(banner,\s*TweenInfo\.new\(0\.4\)", vfx):
        findings.append(
            Finding(
                "BLOCK",
                "VisualFXController.luau:showBanner",
                "Sortie bannière (0.40s) plus longue que l'entrée (0.28s Back Out)",
                "Entrée 0.24s Quart Out et sortie 0.18s Quad Out",
                "Respecte l'asymétrie entrée/sortie de roblox-ui-motion.",
            )
        )


def parse_hud_params(hud: str) -> dict[str, float]:
    def num(pat: str, fallback: float) -> float:
        v = extract_number(pat, hud, fallback)
        return fallback if v is None else v

    # Détecte la formule scale dans applyResponsiveHudScale
    has_ultra = "isUltraCompact" in hud
    has_large = "isLargeDesktop" in hud
    return {
        "has_ultra": 1.0 if has_ultra else 0.0,
        "has_large": 1.0 if has_large else 0.0,
        "scale_ultra": num(r"local scale = if isUltraCompact\s+then ([0-9.]+)", 0.68),
        "scale_compact": num(r"elseif isCompact then ([0-9.]+)", 0.68),
        "scale_mid": num(r"vpY < 640 then ([0-9.]+)", 0.86),
        "scale_large": num(r"elseif isLargeDesktop then ([0-9.]+)", 1.12),
        "scale_hd": num(r"vpY >= 900 then ([0-9.]+)", 1.12),
        "row_ultra": num(r"local rowHeight = if isUltraCompact then ([0-9.]+)", 32),
        "row_compact": num(r"local rowHeight = if isUltraCompact then [0-9.]+ elseif \w+ then ([0-9.]+)", 32),
        "row_desktop": num(r"local rowHeight = [^\n]*else ([0-9.]+)", 38),
        "left_nav_safe_top": 1.0 if re.search(r"ui\.LeftNavColumn\.AnchorPoint\s*=\s*Vector2\.new\(0,\s*0\)", hud) else 0.0,
        "menu_ultra": num(r"local menuBaseSize = if isUltraCompact\w* then ([0-9.]+)", 66),
        "menu_compact": num(r"local menuBaseSize = if isUltraCompact\w* then [0-9.]+ elseif \w+ then ([0-9.]+)", 66),
        "menu_desktop": num(r"local menuBaseSize = [^\n]*else ([0-9.]+)", 54),
        "desktop_large_scale": num(r"if isLargeDesktop then ([0-9.]+) else 1", 1.0),
    }


def parse_close_size(path: Path, name: str) -> tuple[float, float, float]:
    """Retourne (ultra_compact_px, compact_px, desktop_px) pour le CloseBtn."""
    txt = read_text(path)
    # Nouveau format : local closeSz = if isUltraCompact then A elseif ... then B else C
    m = re.search(
        rf"local\s+\w+\s*=\s*if\s+isUltraCompact\s+then\s+([0-9.]+)\s+elseif\s+\w+\s+then\s+([0-9.]+)\s+else\s+([0-9.]+)",
        txt,
    )
    if m and name in txt:
        return float(m.group(1)), float(m.group(2)), float(m.group(3))
    # Fallback direct sur CloseBtn.Size dans bloc compact vs else
    m_c = re.search(rf"{name}\.Size\s*=\s*UDim2\.fromOffset\((\d+),\s*\d+\)", txt)
    all_sizes = [float(x) for x in re.findall(rf"{name}\.Size\s*=\s*UDim2\.fromOffset\((\d+),\s*\d+\)", txt)]
    if all_sizes:
        low = min(all_sizes)
        high = max(all_sizes)
        return low, low, high
    if m_c:
        v = float(m_c.group(1))
        return v, v, v
    return 0.0, 0.0, 0.0


def audit_device_geometry(findings: list[Finding]) -> list[str]:
    hud_txt = read_text(MODULES_DIR / "HudLayoutController.luau")
    hp = parse_hud_params(hud_txt)
    inspect_txt = read_text(MODULES_DIR / "PlantInspectUI.luau")
    popover_txt = read_text(MODULES_DIR / "MachineUIDonorPopover.luau")
    shop_txt = read_text(MODULES_DIR / "ShopUI.luau")
    machine_txt = read_text(MODULES_DIR / "MachineUI.luau")
    quests_txt = read_text(MODULES_DIR / "QuestsUI.luau")
    ret_txt = read_text(MODULES_DIR / "RetentionUI.luau")
    codex_txt = read_text(MODULES_DIR / "CodexUI.luau")

    close_specs = {
        "ShopUI.ShopCloseBtn": parse_close_size(MODULES_DIR / "ShopUI.luau", "ShopCloseBtn"),
        "MachineUI.CloseButton": parse_close_size(MODULES_DIR / "MachineUI.luau", "CloseButton"),
        "QuestsUI.QuestsCloseBtn": parse_close_size(MODULES_DIR / "QuestsUI.luau", "QuestsCloseBtn"),
        "RetentionUI.RetentionCloseBtn": parse_close_size(MODULES_DIR / "RetentionUI.luau", "RetentionCloseBtn"),
        "CodexUI.CodexCloseBtn": parse_close_size(MODULES_DIR / "CodexUI.luau", "CodexCloseBtn"),
    }

    # Inspect scale
    m_insp_ultra = re.search(r"vpY < 390\)[\s\S]{0,120}cardResponsiveScale\.Scale\s*=\s*([0-9.]+)", inspect_txt)
    m_insp_comp = re.search(r"vpY < 450[\s\S]{0,220}cardResponsiveScale\.Scale\s*=\s*([0-9.]+)", inspect_txt)
    m_insp_close = re.search(r"InspectCloseBtn\.Size\s*=\s*UDim2\.fromOffset\((\d+)", inspect_txt)
    insp_close_base = float(m_insp_close.group(1)) if m_insp_close else 28.0
    insp_scale_ultra = float(m_insp_ultra.group(1)) if m_insp_ultra else (float(m_insp_comp.group(1)) if m_insp_comp else 0.52)
    insp_scale_iphone = float(m_insp_comp.group(1)) if m_insp_comp else 0.52
    if m_insp_ultra and m_insp_comp:
        # Vérifier la branche elseif vpY > 0 and vpY < 450
        m_ip = re.search(r"elseif vpY > 0 and vpY < 450 then[\s\S]{0,120}cardResponsiveScale\.Scale\s*=\s*([0-9.]+)", inspect_txt)
        if m_ip:
            insp_scale_iphone = float(m_ip.group(1))

    summary_lines: list[str] = []

    for d in DEVICES:
        is_ultra = d.vp_y < 390
        is_compact = d.vp_y < 450
        is_large = d.vp_y >= 1300
        if is_ultra:
            hud_scale = hp["scale_ultra"]
            row_h = hp["row_ultra"]
            menu_sz = hp["menu_ultra"]
        elif is_compact:
            hud_scale = hp["scale_compact"]
            row_h = hp["row_compact"]
            menu_sz = hp["menu_compact"]
        elif d.vp_y < 640:
            hud_scale = hp["scale_mid"]
            row_h = hp["row_desktop"]
            menu_sz = hp["menu_desktop"]
        elif is_large:
            hud_scale = hp["scale_large"]
            row_h = hp["row_desktop"]
            menu_sz = hp["menu_desktop"]
        elif d.vp_y >= 900:
            hud_scale = hp["scale_hd"]
            row_h = hp["row_desktop"]
            menu_sz = hp["menu_desktop"]
        else:
            hud_scale = 1.0
            row_h = hp["row_desktop"]
            menu_sz = hp["menu_desktop"]

        eff_row_h = row_h * hud_scale
        eff_menu_sz = menu_sz * hud_scale
        eff_left_tile = (65 if is_compact else 68) * hud_scale

        # Zone DynamicThumbstickFrame : gauche 40% × 2/3 bas du safe-frame
        thumb_top = d.safe_h * (1.0 / 3.0)
        if is_compact and hp["left_nav_safe_top"] > 0:
            left_nav_y = 48.0 if is_ultra else 60.0
        elif is_compact:
            left_nav_y = d.safe_h * 0.42 - eff_left_tile * 0.5
        else:
            left_nav_y = d.safe_h * 0.44 - eff_left_tile * 0.5
        left_nav_bottom = left_nav_y + eff_left_tile
        thumb_overlap = d.is_touch and is_compact and (left_nav_y >= thumb_top or left_nav_bottom > thumb_top + eff_left_tile * 0.65)

        if thumb_overlap:
            findings.append(
                Finding(
                    "BLOCK",
                    f"{d.name} · LeftNavColumn",
                    f"Labo/Shop/Bonus placé à Y={left_nav_y:.0f}px (dans DynamicThumbstickFrame dès {thumb_top:.0f}px)",
                    "Ancrer LeftNavColumn en haut-gauche (AnchorPoint 0,0 ; Y=48/60px)",
                    "Évite de bloquer le pouce de déplacement sur téléphone.",
                )
            )

        if d.is_touch and eff_row_h < 44.0:
            findings.append(
                Finding(
                    "BLOCK",
                    f"{d.name} · MenuDrawer",
                    f"Hauteur ligne tactile effective = {eff_row_h:.1f} px (< 44 px)",
                    f"Passer rowHeight à {62 if is_ultra else 54} px en mode compact",
                    "Respecte la cible tactile minimale roblox-ui-review (>= 44 px).",
                )
            )

        if d.is_touch and eff_menu_sz < 44.0:
            findings.append(
                Finding(
                    "BLOCK",
                    f"{d.name} · MenuButton",
                    f"Bouton Menu effectif = {eff_menu_sz:.1f} px (< 44 px)",
                    "Ajuster menuBaseSize / hud_scale pour >= 44 px effectifs",
                    "Cible tactile confortable sur téléphone.",
                )
            )

        # Boutons Fermer modales sur iPhone 17 Pro Max (doivent être >= 44px) et Galaxy A06 (>= 36px)
        if d.is_touch and is_compact:
            min_close_req = 44.0 if d.name == "iPhone 17 Pro Max" else 36.0
            for label, (sz_u, sz_c, _sz_d) in close_specs.items():
                sz = sz_u if is_ultra else sz_c
                if sz < min_close_req:
                    findings.append(
                        Finding(
                            "BLOCK",
                            f"{d.name} · {label}",
                            f"CloseBtn = {sz:.0f}×{sz:.0f} px (< {min_close_req:.0f} px)",
                            f"Agrandir à {int(min_close_req)}×{int(min_close_req)} px",
                            "Un bouton fermer trop petit provoque des taps manqués sur mobile.",
                        )
                    )

        # PlantInspectUI
        insp_scale = insp_scale_ultra if is_ultra else (insp_scale_iphone if is_compact else (1.16 if is_large else 1.0))
        eff_insp_close = insp_close_base * insp_scale
        if d.name == "iPhone 17 Pro Max" and eff_insp_close < 32.0:
            findings.append(
                Finding(
                    "BLOCK",
                    f"{d.name} · PlantInspectUI",
                    f"Scale={insp_scale:.2f} → CloseBtn={eff_insp_close:.1f} px, badge texte={10*insp_scale:.1f} px",
                    "Relever Scale iPhone à 0.84 et InspectCloseBtn à 40×40 px (33.6 px min effectifs)",
                    "0.52× rend la carte presque illisible sur iPhone 17 Pro Max.",
                )
            )

        # PC 27" QHD : vérifier MaxSize adaptatif des modales et desktopLargeScale
        if is_large:
            for mod_name, txt, req_w in [
                ("ShopUI", shop_txt, 1050),
                ("MachineUI", machine_txt, 1050),
                ("QuestsUI", quests_txt, 1000),
                ("RetentionUI", ret_txt, 1000),
                ("CodexUI", codex_txt, 1050),
            ]:
                if f"vpY >= 1300" not in txt:
                    findings.append(
                        Finding(
                            "BLOCK",
                            f"{d.name} · {mod_name}",
                            "MaxSize figé à ~900×600 px (35 % de la largeur sur 2560×1440)",
                            f"Élargir MaxSize à >= {req_w} px quand vpY >= 1300",
                            "Meilleur confort visuel sur écran PC 27\" QHD.",
                        )
                    )
            if hp["has_large"] == 0.0 or hp["desktop_large_scale"] <= 1.0:
                findings.append(
                    Finding(
                        "BLOCK",
                        f"{d.name} · RightHudStack / MiniCompass",
                        "HUD droite non mis à l'échelle sur 2560×1440",
                        "Appliquer scale 1.24 + desktopLargeScale 1.16 quand vpY >= 1300",
                        "Évite des boutons microscopiques sur écran 27\" QHD.",
                    )
                )

        # Keyboard badge check sur mobile
        if d.name == "iPhone 17 Pro Max" and "UserInputService.KeyboardEnabled" not in hud_txt:
            findings.append(
                Finding(
                    "BLOCK",
                    f"{d.name} · Hotbar KeyBadge",
                    "Chiffres clavier 1-9 affichés sur iPhone tactile",
                    "Conditionner keyBadge à UserInputService.KeyboardEnabled",
                    "Supprime le bruit visuel inutile sur téléphone.",
                )
            )

        summary_lines.append(
            f"- {d.name:<18} ({d.vp_x}x{d.vp_y}, safe {d.safe_w}x{d.safe_h}) | "
            f"HUD={hud_scale:.2f}x | Menu={eff_menu_sz:.1f}px | DrawerRow={eff_row_h:.1f}px | "
            f"LeftNavY={left_nav_y:.0f}px (thumb={thumb_top:.0f}px) | InspectScale={insp_scale:.2f}x"
        )

    # Check popover close btn
    m_pop = re.search(r"DonorCloseBtn\.Size\s*=\s*UDim2\.fromOffset\((\d+)", popover_txt)
    if m_pop and int(m_pop.group(1)) < 40:
        findings.append(
            Finding(
                "BLOCK",
                "MachineUIDonorPopover.luau",
                f"DonorCloseBtn = {m_pop.group(1)}×{m_pop.group(1)} px",
                "Passer à 40×40 px",
                "Confort tactile et cohérence avec les autres modales.",
            )
        )

    return summary_lines


def audit_packages_integration(findings: list[Finding]) -> str:
    pkg_dir = ROOT / "src" / "shared" / "Packages"
    expected_items = [
        "spr.luau",
        "CameraShaker",
        "Charm",
        "Vide",
        "Iris",
        "Signal.luau",
        "Spring.luau",
        "TableUtil.luau",
        "Option.luau",
        "Timer.luau",
        "SimplePath.luau",
        "FastCast2",
    ]
    present = 0
    for item in expected_items:
        target = pkg_dir / item
        if target.exists():
            present += 1
        else:
            findings.append(
                Finding(
                    "BLOCK",
                    f"src/shared/Packages/{item}",
                    "Package Roblox absent du dépôt",
                    f"Installer {item} dans src/shared/Packages/",
                    "Tous les addons Luau compatibles doivent être vendored et utilisables par Rojo.",
                )
            )

    wiring_checks = [
        ("PetSimMenuTheme.luau", MODULES_DIR / "PetSimMenuTheme.luau", ["spr", "Signal", "SpringTarget", "ReducedMotionChanged"]),
        ("VFXCore.luau", MODULES_DIR / "VFXCore.luau", ["CameraShaker", "TriggerPresetShake", "_activeCameraShaker:Update"]),
        ("ClientUIStore.luau", MODULES_DIR / "ClientUIStore.luau", ["Charm", "SyncFromGameState", "TriggerCombo"]),
        ("VideComboHud.luau", MODULES_DIR / "VideComboHud.luau", ["Vide", "Vide.spring", "ClientUIStore"]),
        ("DevInspectorUI.luau", MODULES_DIR / "DevInspectorUI.luau", ["Iris", "IsStudio", "DevToolsEnabled", "SliderNum"]),
        ("HudLayoutController.luau", MODULES_DIR / "HudLayoutController.luau", ["SpringTarget", "AnimatePopoverOpen", "AnimateCounterPulse", "ClientUIStore"]),
        ("GardenClient.client.luau", SRC_CLIENT / "GardenClient.client.luau", ["ClientUIStore", "VideComboHud", "DevInspectorUI", "AnimateModalOpen"]),
        ("GameOverUI.luau", MODULES_DIR / "GameOverUI.luau", ["AnimateModalOpen", "SpringStop"]),
        ("MachineUIDonorPopover.luau", MODULES_DIR / "MachineUIDonorPopover.luau", ["AnimatePopoverOpen", "SpringStop"]),
        ("VisualFXController.luau", MODULES_DIR / "VisualFXController.luau", ["SpringTarget", "BannerAnimScale"]),
        ("MachineUI.luau", MODULES_DIR / "MachineUI.luau", ["SpringTarget", "IsReducedMotion", "TriggerPresetShake"]),
        ("BossUI.luau", MODULES_DIR / "BossUI.luau", ["PetSimMenuTheme", "AnimateModalOpen", "SpringTarget", "vpY >= 1300"]),
        ("LeaderboardUI.luau", MODULES_DIR / "LeaderboardUI.luau", ["vpY >= 1300"]),
        ("SettingsUI.luau", MODULES_DIR / "SettingsUI.luau", ["vpY >= 1300"]),
        ("WavePreviewUI.luau", MODULES_DIR / "WavePreviewUI.luau", ["AnimatePopoverOpen", "vpY >= 1300"]),
        ("ShopUI.luau", MODULES_DIR / "ShopUI.luau", ["Timer", "enableHover"]),
        ("VFXManager.luau", MODULES_DIR / "VFXManager.luau", ["TriggerCombo"]),
    ]
    for label, path, tokens in wiring_checks:
        if not path.exists():
            findings.append(
                Finding(
                    "BLOCK",
                    label,
                    "Module client manquant",
                    f"Créer {path.relative_to(ROOT)}",
                    "Requis pour le câblage actif des packages.",
                )
            )
            continue
        txt = read_text(path)
        for tok in tokens:
            if tok not in txt:
                findings.append(
                    Finding(
                        "BLOCK",
                        label,
                        f"Jeton d'intégration absent : {tok}",
                        f"Câbler `{tok}` dans {label}",
                        "Vérifie que chaque package vendored est réellement actif dans le client.",
                    )
                )

    return f"- Packages vendored : {present}/{len(expected_items)} présents dans src/shared/Packages/"


def main() -> int:
    findings: list[Finding] = []
    summary = audit_device_geometry(findings)
    pkg_summary = audit_packages_integration(findings)
    audit_static_rules(findings)

    print("=== SIMULATION GÉOMÉTRIE UI — BRAINROT GARDEN ===")
    for line in summary:
        print(line)
    print(pkg_summary)

    blocks = [f for f in findings if f.severity == "BLOCK"]
    warns = [f for f in findings if f.severity == "WARN"]
    print(f"\n=== RÉSULTAT AUDIT : {len(blocks)} BLOQUANTS, {len(warns)} AVERTISSEMENTS ===")
    for f in findings:
        print(f"[{f.severity}] {f.scope}: {f.before}  ==>  {f.fix}  ({f.why})")

    return 0 if not blocks else 1


if __name__ == "__main__":
    sys.exit(main())
