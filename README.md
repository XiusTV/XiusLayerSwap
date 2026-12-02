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

## The Xius AddOn Suite

Install only the modules you want—every addon integrates seamlessly into **Xius Core**:

| AddOn | Command | Description | Links |
| :--- | :--- | :--- | :--- |
| **Xius Core** | `/xius` | Central settings hub, global frame mover, profiles & QoL toolkit | [CurseForge](https://www.curseforge.com/wow/addons/xius-core) \| [GitHub](https://github.com/XiusTV/XiusCore) |
| **Xius Gear Set** | `/xgear` | Equipment sets, slot flyouts, mount/zone/spec auto-swaps & trinket queue | [CurseForge](https://www.curseforge.com/wow/addons/xius-gear-set/) \| [GitHub](https://github.com/XiusTV/XiusGearSet) |
| **Xius Instances** | `/xinst` | Dungeon & raid maps, boss pins, routes, quests & live location tracking | [CurseForge](https://www.curseforge.com/wow/addons/xius-instances/) \| [GitHub](https://github.com/XiusTV/XiusInstances) |
| **Xius It's Dead** | `/xdead` | Active DoT lethal-threshold prediction, bar overlays & portrait kill markers | [CurseForge](https://www.curseforge.com/wow/addons/xius-its-dead/) \| [GitHub](https://github.com/XiusTV/XiusItsDead) |
| **Xius Kill Streak** | `/xkill` | Ten-tier escalating kill streak announcer, banner & audio callouts | [CurseForge](https://www.curseforge.com/wow/addons/xius-kill-streak) \| [GitHub](https://github.com/XiusTV/XiusKillStreak) |
| **Xius Layer Swap** | `/xlayer` | Zone layer detection, layer-hop requests & automated swap hosting | [CurseForge](https://www.curseforge.com/wow/addons/xius-layer-swap/) \| [GitHub](https://github.com/XiusTV/XiusLayerSwap) |
| **Xius Marks Bar** | `/xmark` | Compact raid target marker bar, pull timers, checks & radial wheels | [CurseForge](https://www.curseforge.com/wow/addons/xius-marks-bar) \| [GitHub](https://github.com/XiusTV/XiusMarksBar) |
| **Xius Max Graphics** | `/xgfx` | Granular graphics presets, screen tints & gather/loot sparkles | [CurseForge](https://www.curseforge.com/wow/addons/xius-max-graphics) \| [GitHub](https://github.com/XiusTV/XiusMaxGFX) |
| **Xius Spell Ranks** | `/xspell` | Outdated action-bar spell rank scanner & one-click upgrade review | [CurseForge](https://www.curseforge.com/wow/addons/xius-spell-upgrade) \| [GitHub](https://github.com/XiusTV/XiusSpellUpgrade) |
| **Xius Threat Meter** | `/xthreat` | Live combat threat meter, aggro alerts & out-of-combat ability estimator | [CurseForge](https://www.curseforge.com/wow/addons/xius-threat-meter) \| [GitHub](https://github.com/XiusTV/XiusThreatMeter) |
| **Xius XP/Rep Tracker** | `/xxp` | HUD XP/reputation card, quest-log predictions & session telemetry | [CurseForge](https://www.curseforge.com/wow/addons/xius-xp-and-reputation-tracker) \| [GitHub](https://github.com/XiusTV/XiusXPTracker) |
| **Xius Debug** | `/xbug` | Clean Lua error, secret-value & combat-taint capture viewer | [CurseForge](https://www.curseforge.com/wow/addons/xius-debug) \| [GitHub](https://github.com/XiusTV/XiusDebug) |

---

## Author & Links

- **Author:** Xius
- **GitHub:** [github.com/XiusTV](https://github.com/XiusTV)
- **Twitch:** [twitch.tv/xiustv](https://www.twitch.tv/xiustv)

*Built with AI-assisted development workflows.*
