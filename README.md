# XP Timeline

**XP Timeline** is a World of Warcraft: Forever (`Interface 16001`) addon that tracks your XP gains on a chronological, level-proportional timeline with per-run dungeon & raid breakdowns, quest turn-in markers, a minimal floating live bar, hypothetical completed-quest XP previews, and full local data logging for future analysis.

Created by **Kornilio Tribalis** for the World Of Warcraft community · Version **0.0.1**

![XP Timeline Screenshot](assets/screenshot.png)

---

## Features

- **Level-Proportional XP Timeline Bar**
  - Gapless segmented bar synced 1:1 with the regular Blizzard XP bar (`UnitXP` / `UnitXPMax`).
  - Color-coded by source: **Amber** (Quests), **Blue** (Dungeons), **Orange** (Raids), **Teal** (Open World Kills), **Purple** (Discovery/Other), and **Gray** (Prior untracked XP).
  - Click any session segment on the chart in the **Timeline** tab to filter the event list underneath to that exact session.

- **Minimal Floating Live Bar**
  - Sleek, transparent, rounded gold-capsule bar showing `+ XP`, `XP/hr`, the proportional XP timeline, and `Ding:` time-to-level (`Next Big Bang` when idle or below 1,000 XP/hr).
  - Fixed minimal height (`22px`), horizontally resizable from the right edge, draggable from **anywhere** on the bar, and right-click opens the settings window.
  - Left-click any session segment on the floating bar to open the **Session Analyzer** popup (mob breakdown, average XP/kill, share bars, rested ticks, and individual kill log).
  - **`Center Bar`** button snaps the bar to the horizontal center of the screen without changing its vertical height.

- **Hypothetical Completed Quest XP**
  - Toggle **`Hyp. Quest XP`** to preview the XP you would gain from turning in all completed quests currently in your quest log—rendered on the timeline bar and the settings XP bar with an animated rising-bubble glow.

- **Smart Consecutive Kill Grouping**
  - Automatically groups consecutive mob kills with nothing else in between into a single session—even across long grinds or AFK breaks—while still logging every raw kill event individually.

- **Per-Run Dungeon & Raid Tracking**
  - Every dungeon (`party`) and raid (`raid`) entry is tracked separately (`Deadmines #1`, `Deadmines #2`, …) with duration, total XP, Quest vs. Mob/Other breakdown, XP/hr, level range, and bosses defeated.

- **Unlimited Local Logging, Backups & Multi-Character Support**
  - Saves **all** events with full metadata (`isoTime`, zone, subzone, `mapID`, group size, rested XP, quest ID/title, mob name, boss kills) locally in `SavedVariables`.
  - Runs independently per character (`XPTimelineDB`) with an account-wide archive (`XPTimelineAccountDB`) viewable in the **`All Characters`** tab.
  - **`Reset All Data`** automatically saves a read-only backup into the **`Old Data`** tab before clearing live data. Both **`Old Data`** and **`All Characters`** support per-level buttons, live-bar previews, and clickable session filtering without touching live tracking.
  - Export copyable **Events CSV**, **Runs CSV**, or **Full JSON** straight from the addon.

---

## Installation

1. Download or clone this repository.
2. Copy the `XPTimeline` folder into your WoW Forever `Interface\AddOns\` directory:
   ```
   World of Warcraft\_forever_\Interface\AddOns\XPTimeline\
   ```
3. Launch the game or run `/reload`.

---

## Slash Commands

| Command | Action |
|---|---|
| `/xpt` | Toggle the main XP Timeline window |
| `/xpt runs` | Open the **Dungeons & Raids** tab |
| `/xpt summary` | Open the **Summary** tab |
| `/xpt bar` / `/xpt live` | Toggle the floating Live Timeline Bar |
| `/xpt minimap` | Toggle the minimap icon |
| `/xpt export` | Open the CSV/JSON data export window |
| `/xpt reset` | Back up and reset live data for the current character |

---

## License

Copyright © Kornilio Tribalis.
