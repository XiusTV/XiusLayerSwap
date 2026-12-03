# Xius Layer Swap

**Xius Layer Swap** is a lightweight zone layer detector, layer-hop requester, and automated swap host for **World of Warcraft: Forever** and **Retail**.

Built as a module for **Xius Core**, **Xius Layer Swap** identifies your active zone layer from nearby creatures, tracks seen zone layers with one-click join buttons, coordinates quiet layer-hop requests, and lets you host automated swaps for other players—all integrated directly into **Xius Core**'s settings window and global frame mover system.

---

## Requirements

- **[Xius Core](https://www.curseforge.com/wow/addons/xius-core)** *(Required)*

---

## Core Features

- **Automatic Zone Layer Detection (`/xlayer`):** Identifies your current layer from nearby creature IDs (nameplates, target, mouseover, and party targets—ignoring pets and totems), labels distinct zone layers (`Layer A`, `Layer B`, `Layer C`, etc.) with 1-hour memory, and displays active world-refresh countdowns.
- **Smart Auto-Read Nameplate Scan:** Optionally toggles enemy/NPC nameplates briefly when your layer is unknown (outside combat, groups, instances, and flight paths) and immediately restores your nameplate settings afterward.
- **Main Panel & Compact Mini Bar:** Movable, `Esc`-closable main panel showing your current layer, zone status, one-click **Swap** / **Host** controls, and up to 5 recently seen **Zone Layers** with **Join** buttons—paired with a draggable **Mini Bar** (`Left-Click` to toggle panel, `Right-Click` to toggle hosting, `Shift+Right-Click` to hide).
- **Quiet Layer-Hop Requests:** Sends layer-swap requests cleanly via hidden addon whispers and zone searches (prioritizing known hosts and skipping players asked recently), with a chat-box fallback when direct messaging is restricted.
- **Automated Group Leave & Verification:** Confirms after joining a host whether your layer actually changed—automatically leaving the host's group once the swap completes, or leaving and prompting a re-ask if the host was on the same layer.
- **Configurable Swap Hosting:** Optional host mode that invites eligible layer-hoppers in your zone with per-player cooldowns, burst rate limiting, distance filtering (`Skip askers near you`), and automatic pausing inside instances, raids, Group Finder, world-refresh countdowns, or combat. Turning hosting off cleanly removes guests you invited.
- **Xius Core Integration:** Registers its settings panel (`/xius xlayer`) and movable frames (**Layer Swap Panel** and **Layer Swap Mini Bar**) inside **Xius Core**'s global frame unlock system.

---

## Slash Commands & Controls

| Action | Command / Input |
| :--- | :--- |
| Toggle Layer Swap Panel | `/xlayer` |
| Open Layer Swap Settings | `/xlayer config` *(or `/xius xlayer`)* |
| Request Any Different Layer | `/xlayer swap` |
| Request an Unseen Layer *(Forever)* | `/xlayer swap new` |
| Request a Specific Zone Layer | `/xlayer swap B` *(use any zone layer letter)* |
| Cancel Active Swap Request | `/xlayer stop` |
| Toggle / Set Swap Hosting | `/xlayer host` *(or `/xlayer on` / `/xlayer off`)* |
| Remove Invited Guests | `/xlayer kick` |
| Toggle Compact Mini Bar | `/xlayer mini` |
| Print Status & Diagnostics | `/xlayer status` |
| Mini Bar Controls | `Left-Click` Panel \| `Right-Click` Host \| `Shift+Right-Click` Hide |

---

## 🧩 More From Xius

- **[Xius Core](https://www.curseforge.com/wow/addons/xius-core)** — Central dark-mode settings hub, Quality of Life automation, Flight Map upgrade, and Account Gold tracker
- **[Xius Debug](https://www.curseforge.com/wow/addons/xius-debug)** (`/xbug`) — Unified Lua error and taint capture viewer
- **[Xius Gear Set](https://www.curseforge.com/wow/addons/xius-gear-set)** (`/xgear`) — Equipment manager, slot flyouts, gear automation, and trinket queue
- **[Xius Instances](https://www.curseforge.com/wow/addons/xius-instances)** (`/xinst`) — Interactive dungeon maps, boss pins, loot viewer, and recommended routes
- **[Xius It's Dead](https://www.curseforge.com/wow/addons/xius-its-dead)** (`/xdead`) — DoT kill prediction overlays on unit frames and nameplates
- **[Xius Kill Streak](https://www.curseforge.com/wow/addons/xius-kill-streak)** (`/xkill`) — Ten-tier escalating PvE/PvP kill streak announcer
- **[Xius Layer Swap](https://www.curseforge.com/wow/addons/xius-layer-swap)** (`/xlayer`) — Open-world layer detection, swap requests, and automated hosting
- **[Xius Marks Bar](https://www.curseforge.com/wow/addons/xius-marks-bar)** (`/xmark`) — Compact raid marking bar, radial mark wheels, and pull timers
- **[Xius Max Graphics](https://www.curseforge.com/wow/addons/xius-max-graphics)** (`/xgfx`) — Tiered graphics presets, color tints, and gathering/quest sparkles
- **[Xius Spell Upgrade](https://www.curseforge.com/wow/addons/xius-spell-upgrade)** (`/xspell`) — Action-bar spell upgrade scanner and one-click upgrade workspace
- **[Xius Threat Meter](https://www.curseforge.com/wow/addons/xius-threat-meter)** (`/xthreat`) — Real-time group threat meter and out-of-combat Ability Threat Estimator
- **[Xius XP/Rep Tracker](https://www.curseforge.com/wow/addons/xius-xp-and-reputation-tracker)** (`/xxp`) — Movable XP, reputation, battleground record, and session telemetry HUD card

---

## Author & Links

- **Author:** Xius
- **GitHub:** [github.com/XiusTV](https://github.com/XiusTV)
- **Twitch:** [twitch.tv/xiustv](https://www.twitch.tv/xiustv)

*Built with AI-assisted development workflows.*
