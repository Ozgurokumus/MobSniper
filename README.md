# MobSniper (World of Warcraft: Forever)

Mob & ground object scanner, interactive 3D creature inspector, color-coded World Map / Minimap spawn overlay, and one-click/keybind targeter for **World of Warcraft: Forever (1.60.x)**.

## Screenshots

### Main Window, Watch List & 3D Spawn Map Preview
Search across **My Quests**, **Quest**, **Drop**, **Mob**, **Object**, **Players**, **Recent**, and **Saved** tabs while inspecting interactive 3D creature models and zoomable spawn maps with nearest coordinates and 1-click 3D waypoints.

![MobSniper Main Window and 3D Spawn Map](screenshots/main-window-3d-spawn-map.png)

### Quest Target Breakdown & Multi-Floor Dungeon Maps
Expand active or database quests to toggle individual mob, ground object, or quest location targets, preview multi-floor dungeon and raid maps (with **ForeverDungeonJournal** integration), and hover pins for live quest progress.

![Quest Targets and Multi-Floor Dungeon Map](screenshots/quest-targets-dungeon-map.png)

### Class & Level Player Radar
Track players matching custom class, level range, and faction/hostility combos, save reusable radar presets, and inspect live 3D player previews.

![Class and Level Player Radar](screenshots/player-class-level-radar.png)

### Live Detection Banner & Floating SNIPE Bar
Get instant on-screen `FOUND:` alerts with clickable 3D portraits on the floating **SNIPE** bar for one-click/keybind targeting, skull marking, and 3D pings.

![Live Detection Alert Banner and Floating SNIPE Bar](screenshots/live-detection-snipe-bar.png)

## Installation
1. Install via **CurseForge** or copy the `MobSniper` folder into your WoW: Forever AddOns folder:
   ```
   World of Warcraft\_forever_\Interface\AddOns\MobSniper\
   ```
2. Restart WoW (or `/reload`) and ensure **MobSniper** is enabled.
3. Keep **Questie** enabled for full Quest, Drop Item, Mob, Ground Object, and Spawn Coordinate search (also works standalone with your Quest Log + manual targets). **OpenMap** is supported natively via `OpenMapAPI`.

## Features
- **Complete Quest, Drop Item, Mob & Ground Object Search:** Search across **My Quests** (automatically skips already-completed quest objectives), **Quest**, **Drop**, **Mob**, **Object**, **Recent**, and **Saved** tabs. Automatically resolves bosses that drop interactable quest objects (e.g., *Araj the Summoner* for *Alas, Andorhal*).
- **World Map & Minimap Spawn Overlay:**
  - Per-mob color-coded spawn dots and dashed patrol routes layered cleanly above Questie and OpenMap.
  - Interactive **Zone Spawns** legend (left-click to isolate a mob, right-click to drop a 3D waypoint) and a non-overlapping World Map toggle button + OpenMap menu toggle.
- **Interactive 3D Viewer & Zoomable Spawn Map Side Panel:**
  - Standing 3D mob preview with left-drag 360° rotation, scroll-wheel zoom (`0.5x–2.3x`), and right-click reset.
  - OpenMaps-style interactive zone mini-map with `1.0x–12.0x` cursor-anchored scroll zoom, drag-pan, real WoW minimap terrain tiles (`Auto / Sat / Map`), `Focus`, and click-to-pin 3D waypoints.
- **Ground Object / Cache / Herb Radar:**
  - Hovering watched chests, caches, herbs, or quest objects triggers alerts and optional **Auto-Pin** 3D SuperTrack waypoints.
  - Reversible **Obj Glow** toggle enables Blizzard's native Soft-Target Interact icon + Outline Mode glow.
- **Auto-Scanner, Customizable Alerts & Party Sync:**
  - Scans visible nameplates, mouseover, target, focus, and group targets every `0.5s`.
  - Floating **SNIPE** bar with instant persistent 3D portraits, optional **Skull Mark**, **3D Ping**, **Alert Popup** toggle (`/ms banner`), **Alert Sound**, **Party Sync**, and **Party Chat**.
  - Bind a key under `Escape → Key Bindings → AddOns → MobSniper → Target Watched Mob`.

## Slash Commands
- `/ms` or `/mobsniper` — Toggle main window
- `/ms <query>` — Open search directly for a quest, item, mob, or object
- `/ms add <name>` / `/ms clear` — Add a target or clear Watch List
- `/ms pin [name]` — Drop a native 3D SuperTrack waypoint to the nearest spawn
- `/ms map [name]` — Open & zoom the World Map (or glide OpenMap) straight to the target
- `/ms banner` — Toggle the on-screen `FOUND:` alert popup
- `/ms plates` — Enable optimal mob-scanning nameplates (`Enemies ON`, `Always Show ON`, `Minor ON`, `45 yd max`)
- `/ms show` / `/ms hide` / `/ms reset` — Show, hide, or reset floating bar position

## Tip for Best Scanning
Turn **Enemy Nameplates ON** (`V` by default) so the scanner detects and alerts on watched mobs as soon as they enter nameplate range.
