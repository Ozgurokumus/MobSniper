# MobSniper (World of Warcraft: Forever)

Mob scanner, auto-marker, alert banner, and one-click/keybind targeter for **World of Warcraft: Forever (1.60.x)**.

## Installation
1. Copy the `MobSniper` folder into your WoW: Forever AddOns folder:
   ```
   World of Warcraft\_forever_\Interface\AddOns\MobSniper\
   ```
2. Restart WoW (or `/reload`) and ensure **MobSniper** is enabled.
3. Keep **Questie** enabled for full Quest Name & Drop Item search (also works standalone with your Quest Log + manual mob names).

## Features
- **Periodic Auto-Scanner (0.5s):** Continuously scans all visible nameplates (`C_NamePlate`), mouseover, target, focus, and party/raid targets for your watched mobs.
- **Auto-Mark & Alert:** As soon as a watched mob is spotted alive, MobSniper automatically:
  - Marks it with **Skull** directly on its nameplate (when solo or party leader/assist)
  - Plays the **Raid Warning** alert sound
  - Pops up a center-screen **"FOUND: <Mob>"** banner and flashes the floating **SNIPE** button
  - Optionally announces in `/p` + `/incoming` (with anti-spam per mob)
- **One-Click / Keybind Targeting:** Blizzard's WoW: Forever API blocks automatic `/target` on a background timer (hardware event required), so **Left-Clicking** the floating button (or pressing your keybind under `Escape → Key Bindings → AddOns → MobSniper → Target Watched Mob`) immediately targets the next living mob on your list and optionally sends a **Party Ping** (`/ping [@target] warning`).
- **Search by Quest Name, Drop Item, or Mob Name:** Type `/mobsniper` (or `/ms`) or **Right-Click** the floating button.

## Tip for Best Periodic Scanning
Turn **Enemy Nameplates ON** (`V` by default) so the periodic scanner detects, auto-marks, and alerts on watched mobs as soon as they enter nameplate range.
