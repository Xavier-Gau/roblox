# CRUX: Climbing Gym & Mountains

Playable **Lean Launch MVP** of **CRUX: Climbing Gym & Mountains**, built with [Rojo](https://rojo.space/) (`7.8.1`) and strict-friendly Luau.

## Quick Play (Roblox Studio)
1. Download **`CRUX.rbxl`** from the root of this repository (or from the GitHub Actions `CRUX-rbxl` workflow artifact).
2. Double-click **`CRUX.rbxl`** to open it in Roblox Studio.
3. Click **Play** — DataStore automatically falls back to clean in-memory session storage in unpublished local places, so there are zero errors out of the box.

## What's Included in the MVP
- **Basecamp Plaza (~1,500×1,500 valley):** Trails radiating to 3 launch mountains, **Summit Board**, **Climbing Gym** (5 stations + Ticket Desk), **Outdoor AFK Yard**, and **Gear Shop**.
- **3 Launch Mountains (`src/shared/Config/Mountains.luau`):**
  | Mountain | Height | Moves | Rest Ledges | Gate CR | Crux (Reach / Jump) | Rewards (1st / Repeat) |
  | --- | ---: | ---: | --- | ---: | --- | --- |
  | **Pebble Hill** | 60 | 10 | None | 5 | 6.0 / 7.0 | 100 / 30 coins |
  | **Granite Ridge** | 120 | 20 | Every 16 moves | 20 | 6.8 / 8.0 | 400 / 100 coins |
  | **Pine Crag** | 200 | 33 | Every 21 moves | 45 | 7.8 / 9.3 | 1,200 / 300 coins |
- **5 Stats (`Lv 1–40`, `CR = 5–200`, `src/shared/Config/Stats.luau`):**
  - **Reach** (`Campus Board`): `6.0 + 0.20 * L` studs
  - **Jump** (`Dyno Pads`): `7.0 + 0.25 * L` studs
  - **Grip** (`Hangboard`): `100 + 5 * L` stamina pool
  - **Technique** (`Slab Route`): `MoveCost = max(3.0, 6 * (1 - 0.012 * L))`, `PerfectWindow = 0.15 + 0.005 * L` s (50% stamina cost on Perfect timing)
  - **Endurance** (`Traverse Wall`): `4 + 0.15 * L` stamina/sec recovery on rest ledges
  - **XP Curve:** `XP(L -> L+1) = floor(50 * 1.10^(L-1))` (geometric cumulative milestones: L10 = `679`, L20 = `2,558`, L30 = `7,432`, L40 = `20,072`)
- **Mountain climbing:** Each fifth of the route uses one station, in order: Campus Board, Slab Route, Traverse Wall, Hangboard, and Dyno Pads. A successful cue advances one hold. The server checks station inputs, timing, distance, stamina, and summit rewards. Reach and Jump still gate physical gaps. Ledges restore stamina and serve as slip checkpoints. Exit Climb or Backspace returns the climber to the base pad.
- **Route configuration:** Pebble Hill is Easy, Granite Ridge is Medium, and Pine Crag is Hard. Set a mountain’s optional five-entry `segmentOrder` in `src/shared/Config/Mountains.luau` to override the default station order. Percentage boundaries take effect after the first whole hold that reaches each fifth. On the 33-move route those holds are 7, 14, 20, and 27.
- **Gym (`GymService` + `GymMinigameController`) — Dual-Stat Training (100% Primary + 50% Secondary XP):**
  - Each station uses its primary stat level (1–40) to set the difficulty shown on the HUD. **Leave Training**, Backspace, or X returns you to the mat. Leaving before 10 seconds earns zero XP. After that, both XP awards scale with elapsed time and performance.
  - Ticket pricing: `10 min = 100 + 6 * CR`, `30 min = 2.5×`, `60 min = 4×` (first 3 sessions free via **Welcome Pass**). Timer only counts down inside the Gym.
  - **5 Distinct 45-Second Minigames** (scaled by performance `0.6–1.5`):
    - **Slab Route (`+Technique` & `+Endurance`):** Project Sekai-style 4-lane rhythm highway (`D/F/J/K` or Arrows + 4 mobile tap zones).
    - **Campus Board (`+Reach` & `+Grip`):** osu!-style numbered approach-circle aim & timing targets (`300 / 100 / Miss`).
    - **Dyno Pads (`+Jump` & `+Reach`):** Vertical precision charge & launch power bar with a moving green sweet spot.
    - **Hangboard (`+Grip` & `+Technique`):** Vertical grip-tension balance bar, heat/pump meter, and `SHAKE OUT / CHALK UP` release windows.
    - **Traverse Wall (`+Endurance` & `+Jump`):** Strict directional arrow combo sequences (`Sprint`) + hands-off `Breathe / Hold Still` recovery phases.
- **AFK Yard (`YardService`):** Free outdoor training for 1 stat at a time (`5 XP/min + 2 coins/min`), capped at `90 min/day` (resets `00:00 UTC`), with a **Rest Set** check-in every 4 minutes (pauses credit instead of kicking).
- **Gear Shop (`Gear.luau` + `EconomyService`):** 5 generic slots (`Chalk Bag`, `Climbing Shoes`, `Harness`, `Dyno Boots`, `Reach Gloves`) × 4 tiers (`+2 / +4 / +6 / +8` effective levels at `1,500 / 6,000 / 20,000 / 60,000` coins).
- **Persistence (`DataService`):** Saves stats, XP, coins, first-clear flags, owned gear, Welcome Pass count, remaining gym ticket time, and daily Yard timer via `DataStoreService` with an automatic Studio/offline in-memory fallback.

## Developer testing panel

In Studio, open **[DEV]** with the button, F9, or Backquote. Live access requires an entry such as `[123456] = true` in the server-only `DEV_USER_IDS` table in `src/server/DevAccess.luau`. Actions affect the requesting player. Custom coins add the entered amount, and Reset Data restores the default profile.

## Project Layout
```
default.project.json         # Rojo project config (Static Baseplate, BasecampSpawn, Lighting)
rokit.toml                   # Tool pinning (rojo 7.8.1)
CRUX.rbxl                    # Compiled playable Roblox Studio place file
.github/workflows/
  build-rbxl.yml             # CI: runs Luau unit tests, builds & uploads CRUX.rbxl
src/
  shared/
    Config/
      Stats.luau             # Stat formulas, CR, XP curve (pure Luau)
      Mountains.luau         # 3 launch mountains & route geometry (pure Luau)
      Gear.luau              # 5 gear slots × 4 tiers (pure Luau)
      GymTiers.luau          # Ticket pricing, Welcome Pass, round XP & Yard constants
    Remotes.luau             # RemoteEvent / RemoteFunction registry
    WallGenerator.luau       # Procedural Basecamp, Gym, Yard, Gear Shop & 3 Mountains
  server/
    Init.server.luau         # Server bootstrapper
    DataService.luau         # DataStore + in-memory fallback
    StatService.luau         # Effective stats, CR, XP level-ups
    EconomyService.luau      # Coins & Gear Shop purchases
    ClimbService.luau        # Server-authoritative climbing & safe slips
    GymService.luau          # Timed tickets & validated 45s training rounds
    YardService.luau         # Free AFK Yard & 4m Rest Set check-in pause
  client/
    Init.client.luau         # Client bootstrapper
    UIController.luau        # HUD, modals, Route Cards, Summit Board, toasts
    ClimbController.luau     # Segment HUD, hold selection, and station controls
    GymMinigameController.luau # 5 interactive 45s training minigames
tests/
  runTests.luau              # Standalone Luau unit test suite
```

## Local Development & Verification
```bash
# Run unit tests
luau tests/runTests.luau
lune run tests/devRemote.luau
lune run tests/climbSegments.luau

# Compile playable Roblox place file
rojo build -o CRUX.rbxl
```
