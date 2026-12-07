# Neon Brass simulation core (SIM lane)

This document covers `game/sim/` and `game/data/`. The binding contract is `docs/spec.md`, and this file explains how the sim implements it, what it adds, and anything that is not obvious from the code.

## Files

| file | what |
|---|---|
| `game/sim/sim.gd` | `class_name Sim` (RefCounted): the whole deterministic simulation and the spec §2 API |
| `game/sim/pathfinder.gd` | grid A* (preloaded by `sim.gd`, no `class_name`) |
| `game/sim/selftest.gd` | headless self-test, scripted bot, perf bench and balance sweep |
| `game/data/units.json`, `buildings.json` | per-faction stats (display names are ours) |
| `game/data/rules.json` | global rules: start brass and workers, pop cap, queue size, tick cap, fog and scan intervals, ranges |
| `game/data/maps/district_one.json` | the 64×64 ladder map (point-symmetric) |
| `game/data/maps/test_small.json` | a 32×32 map used by unit checks |
| `game/data/maps/gen_maps.py` | generator for both maps (`python3 game/data/maps/gen_maps.py`) |

## Running the checks

```sh
godot --headless --path game -s res://sim/selftest.gd                         # ~7 s, exit code 0 = pass
godot --headless --path game -s res://sim/selftest.gd -- --balance --seeds=6  # adds a bot-vs-bot sweep
```

The self-test covers:
- error codes
- economy (income, Suits carry more, pop cap, can't afford)
- placement and construction
- training, rally and cancel
- combat (1v1, splash, building attack, HQ kill wins, tick cap)
- fog (visible vs last-known, ghosts in `view`)
- hijack (convert, cooldown, `no_ability`)
- the shape of `observe` and `view`
- determinism: the same seed and commands give an identical `state_hash` every 100 ticks; a replay from `action_log` gives the same final hash, including after a JSON round trip; a different seed diverges
- a bot-vs-bot smoke match played to a winner
- a performance bench of about 100 entities in a large fight (must be at least 2000 ticks/s)

## Conventions

- **Positions:** stored as integer milli-tiles (1 tile = 1000). Every API boundary uses **float tiles**: the `x`/`y` in commands, `view` and `observe`. Entity `x,y` is always the **centre** of the entity, including buildings and brass nodes.
- **Tiles:** tile `(tx,ty)` covers `[tx, tx+1)`, and its centre is `tx + 0.5`. `build` takes the **top-left tile** of the footprint (integers). `observe` gives each building's `tile: [tx,ty]`, and `view` gives `tx, ty, w, h`.
- **Integer math:** state uses integers only. `Sim.isqrt` seeds with float `sqrt` and then corrects with integer comparisons, so its result is exactly `floor(sqrt(n))`. Floats appear only when converting at the API boundary, such as the facing angle in `view`.
- **Entity order:** entities live in `_order`, sorted by ascending id. Ids are never reused.
- **RNG:** the only random draw is the ±10 % damage jitter in `_fire`. It uses `rng` (seeded from `config.seed`) and is advanced only inside `step()`.
- **`state_hash()`:** a 32-bit FNV-style mix of every alive entity's core fields, each player's brass and key stats, the RNG state, projectiles and the pending command count. It is always below 2^32, so it survives a JSON round trip exactly.

## Tick order (`step()`)

1. Apply queued commands with `apply_tick <= tick`, ordered by (apply_tick, submit order). Each one is re-validated, and only the ones that apply cleanly go into `action_log()` with `tick` set to the current tick.
2. Rebuild the spatial cells: 8×8-tile buckets used for target scans and splash.
3. Update every alive entity in id order. Units run their order logic, auto-acquire, fire and move. Buildings progress training and run the HQ turret.
4. Resolve projectiles whose impact tick has arrived.
5. Clean up the dead: emit events, update stats, unblock footprints, and check whether an HQ has fallen.
6. Run separation (local avoidance) on even ticks.
7. Recompute fog every `fog_interval` ticks (10, so twice a second).
8. Check elimination every 100 ticks, and apply the tick cap.
9. `tick += 1`.

`events_since(t)` returns events with `e.tick >= t`. An event's `tick` is the index of the step that produced it, so after that step `sim.tick == e.tick + 1`. A renderer can therefore do `evs = sim.events_since(seen); seen = sim.tick` and never see an event twice. Events are kept for 600 ticks.

## Commands

`submit(player, cmd, apply_tick=-1)`:
1. Normalises the command. Ids may be ints, integral floats from JSON, or numeric strings. A single `unit` is accepted where `units` is expected. `x`/`y` are snapped to 0.001 tiles.
2. Validates it against the current state, **plus reservations for this player's commands that are queued but not yet applied** (brass, queue slots, pop, and the footprints of pending builds). This means two `train` calls in one decision cannot both succeed at submit time if only one is affordable.
3. Queues it. It returns `{"ok":true,"apply_tick":T}`, or `{"ok":false,"error":code,"detail":human_text}`. A rejected command never changes state.

A queued command is re-validated when it is applied. If the world changed and it now fails (for example, the unit died), it is dropped, left out of `action_log`, and shows up in `observe().events` as `"<tool> rejected at apply: <code>"`.

**Stale ids in multi-unit commands** (`move`, `attack_move`, `stop`, `attack`, `gather`, `group set`; issue #24): dead or unknown ids are skipped, and the command runs for the listed units that are still alive. This applies both at submit time and when the command is applied. An LLM's unit lists are often 50–200 ticks old by the time they are applied, which is why this rule exists.
- The submit result then carries `"skipped":[ids]`. When nothing was skipped, the result has no `skipped` key.
- At apply time a skip leaves the event `"<tool> applied without N dead/unknown unit id(s) [ids]"`.
- The command fails with `dead` or `no_such_entity` only when none of the listed units is left. Ids are sorted, so the error is the one for the lowest id.
- A live id that is not one of the player's units still rejects the whole command (`not_owner` / `bad_args`), because that means the order itself is wrong.
- Single-unit commands (`build`, `use_ability`) behave as before.
- `action_log` keeps the command as submitted, including the stale ids. Replays apply the same filtering, so they stay deterministic.

Special cases:
- `wait` and `note` return `ok` and are never queued.
- `group` is handled immediately. `set` is written to the action log at the current tick, so replays restore groups. `recall` returns `{"ok":true,"units":[alive ids]}` and is not logged.

The error codes are exactly the ones in spec §5. Notes on when each applies:
- `not_visible`: the target of `attack` or `use_ability` is not in the player's current visibility, or a `gather` node is on an unexplored tile.
- `requires_building`: placing a factory before a barracks is finished, or training in a building that is still under construction.
- `bad_placement`: off-map, overlapping terrain, a building or a brass node, any footprint tile still unexplored, or overlap with a pending build.
- `attack` with a mix of armed and unarmed units: the unarmed ones ignore it. If no unit in the list is armed, the result is `bad_args`.

### Replays

`Sim.replay_hash(config, actions, ticks)` and `sim.run_actions(actions, ticks)` rebuild a match: before each `step()` they submit every logged action whose `tick == sim.tick`, with `apply_tick = sim.tick`. Submitting at the recorded tick matters, because validation reads the current state. Do not pre-submit the whole log with future apply ticks.

## Movement

- **Pathfinding:** 8-connected A* with octile costs (10/14) and no corner cutting. The goal is a tile rectangle: a point for moves, the ring around a node or building for gather, deposit and build. If the goal is unreachable, the path goes to the closest expanded tile. The heap key is `(f, h, euclid², index)`, and the euclidean term makes paths mirror-equivalent for both players.
- **Path smoothing:** waypoints are tile centres where the direction changes. For point goals within 12 tiles that have a clear straight line (sampled every 0.3 tile), the unit moves straight and skips A*. This shortcut covers most chase paths.
- **Path budget:** at most 8 A* runs per tick. Units over budget wait a tick, deterministically in id order.
- **Group moves:** the first unit (lowest id) goes to the exact point. The others take open tiles around it, ordered by distance from the exact point and then by distance to the group's centroid. If the point is blocked, as when you target the enemy HQ's centre, the nearest open tile is chosen with the same rule. Measuring from the exact point instead of its floored tile was needed for fairness. Without it, attacks on the enemy HQ centre went behind the HQ for player 0 and in front of it for player 1.
- **Blocked tiles:** a unit never moves into a blocked tile. If a step would clip a corner, it slides back to its tile centre, and after 30 such ticks it re-paths.
- **Local avoidance:** on even ticks, overlapping units are pushed apart (sort-and-sweep on x, at most 60 mt per pair). Units that are attacking hold their ground. Gathering and constructing workers pass through other units.

## Combat

- **Range:** measured edge to edge. For a unit target it is the centre distance minus the target's radius. For a building or node it is the distance to the footprint rectangle.
- **Damage:** `max(1, dmg*jitter - armor)`, where jitter is 90–110 %. Tanks deal `building_pct` (150 %) against buildings.
- **Projectiles:** infantry hit instantly (`projectile_ticks` 0). Tanks fire shells that land `projectile_ticks` later. Shells home onto the target's current position if it is still alive; otherwise they land where the target was. Splash hits enemy units within `splash` plus their radius for `splash_pct` of the damage. Each shot emits a `shot` event (`tx`, `ty`, `travel_ticks`), and the impact emits a `hit` event (`damage`, `splash`).
- **Rattletrap shells** slow the target by `slow_pct` for `slow_ticks` (the "EMP-slow shot").
- **Auto-acquire:** checked every 5 ticks, staggered by id, for idle units (radius = range + 1.5 tiles) and attack-moving units (radius = vision). Priority is armed units, then unarmed units, then buildings, then the nearest. Only currently visible enemies are considered. Idle units drop targets that leave their vision. Idle armed units fire back at whoever damages them.
- **HQ turret (an addition, see below):** the HQ shoots units within 6.5 tiles of its centre, 10 damage per second.
- **Alerts:** the first damage to any of a player's entities in a 10-second window emits an `alert` event and an `observe` event line.

## Economy and construction

- **Gather loop:** the worker walks to the node, mines for `gather_ticks` (taking `carry` brass), walks to its HQ, deposits, and repeats. When the node runs out, it moves to the nearest explored node within 16 tiles, or goes idle. The drop-off HQ is cached per worker.
- **Sharing nodes:** any number of workers can mine one node.
- **`build`:** brass is charged when the command is applied, and the construction site appears immediately at 10 % hp and blocks its footprint. Units standing on it are moved out. The worker walks to the site, then adds 1 progress per tick while adjacent, and hp grows with progress. The site emits `build_start` and then `build_done`.
- **Training:** brass and pop are reserved when a unit is queued. `cancel` refunds the full cost. A trained unit appears on the free tile around the building that is closest to the rally point (or to the map centre). A rally set on a node makes new workers gather there automatically.
- **Pop cap:** a fixed 40 (spec §3), set in `rules.json`.

## Fog of war

- **Visibility:** recomputed every 10 ticks as tile discs of radius `vision/1000` centred on each own entity's tile. `explored` only ever grows.
- **Enemy buildings:** remembered in `Player.known` (type, footprint, `last_seen_tick`) once seen. They are dropped when the player sees the spot empty again.
- **`observe`:** `visible_enemies` holds only what is currently visible (units and buildings). `known_enemy_buildings` holds every remembered enemy building, including ones visible now.
- **`view`:** for a player, shows own entities, currently visible enemies, brass nodes on explored tiles, and remembered buildings that are not currently visible as `"ghost": true` (hp -1, plus `last_seen_tick`). `view(-1)` is omniscient, and its `visible`/`explored` are all ones.

## Winning

1. An HQ is destroyed: the other player wins. If both fall on the same tick, the result is 2 (draw).
2. **Elimination (an addition, see below):** checked every 100 ticks. A player with no units, nothing in production or under construction, and not enough brass for the cheapest unit any of their finished buildings can train can never act again, so they lose. If both players are in that state, HQ hp % decides.
3. Tick cap (`max_ticks`, default 72000): the higher HQ hp % wins, and equal is a draw (2).

## observe() / view() details and deviations from spec §9

`observe(p)` follows §9, with these choices:
- `own.hq.queue` uses the same `[{unit,left_ticks}]` format as other buildings. The §9 example shows a bare list of names.
- Every building has `tile:[tx,ty]` (its top-left); its `x,y` is the centre. Unfinished buildings have `progress` (0–100).
- `visible_resources[].x/y` are the node **centres** (for example 13.5), the same as every other entity. Using tile corners made a nearest-node bot asymmetric between the two sides.
- Units also report `orders` (`idle|move|attack|attack_move|gather|build|ability`). Workers report `carrying` and, while gathering, `target` = node id. Hacker infantry report `ability:"hijack"` and `ability_ready_in` (ticks). Slowed units report `slowed:true`.
- `map` adds `your_start` and `enemy_start` (HQ centres; start positions are public in 1v1).
- `available.build_spots["3x3"]`: up to 3 valid top-left tiles near the HQ with a 1-tile walkway, ready to pass to `build`.
- `events`: human-readable lines from the last 10 s (at most 12), such as finished units and buildings, losses, kills, attack alerts, hijacks and commands rejected at apply.
- When a player has more than 30 units, `own.units` collapses to one entry per type: `{type,count,ids,center,hp_pct,states}`.
- `last_decision` holds whatever the runner last passed to `sim.set_last_decision(p, {...})`.

`view(p)` entities have every key in spec §2, plus:
- all entities: `faction`
- units: `order`, `radius`, `slowed`
- buildings: `tx, ty, w, h, queue, train_progress`
- resources: `amount`, `tx, ty, w, h`

The returned dictionary also has `tick`, `width` and `height`.

`stats()` is keyed by **int** player index (0, 1). Each entry holds `faction, brass, resources_gathered, units_built, units_lost, kills, buildings_built, buildings_lost, value_destroyed, value_lost, brass_spent, hq_hp, hq_max_hp, pop`. `value_*` is the brass cost of what was destroyed, which is what the spec §11 reward shaping needs.

## Extra public helpers (not in spec §2)

- `set_last_decision(p, d)`: used by the runner to fill `observe().last_decision`.
- `Sim.replay_hash(cfg, actions, ticks)` (static) and `run_actions(actions, ticks)`: replay helpers.
- Map and terrain queries: `placement_error(p, type, tx, ty) -> ""|code`, `is_visible_to(p, id)`, `is_blocked(tx, ty)`, `terrain_tiles()` (map rows: `#` blocked, `~` decoration), `map_size()`.
- `faction_of(p)`, `display_name(faction, type)`, `pop_cap(p)`.
- `debug_spawn`, `debug_set_brass`, `debug_ent`: **test only**. They bypass the action log, so a replay will not reproduce them.

## Additions beyond spec, for the lead to ratify

1. **HQ turret:** the HQ attacks enemy units, and both factions get the same turret. Without it, an early trickle of units can end a game against an undefended base, and matches ran 4–5 minutes.
2. **Elimination rule:** without it, games where both sides lost every worker stalled until the 60-minute cap.
3. Extra fields in `observe`, `view`, `stats` and events (listed above), and the extra helpers.

## Balance (v1 numbers)

| | Hackers | Suits |
|---|---|---|
| worker | Tinker: 45 brass, 11 s, 40 hp, carries 8 | Clerk-Unit: 55 brass, 13 s, 50 hp, carries **10** |
| infantry | Cutout: 43, 9 s, 50 hp, 6 dmg / 0.75 s, range 5, speed 3.0 t/s, **hijack** | Enforcer: 85, 16.5 s, **2 pop**, 105 hp, armour 1, 11 dmg / 0.9 s, range 5, speed 2.3 t/s |
| tank | Rattletrap: 135, 20 s, 230 hp, 22 dmg / 2 s, splash 0.8 t, range 5, **slows** | Brassback: 210, 32.5 s, 420 hp, 30 dmg / 2.5 s, splash 0.9 t, range 5.5, speed 1.7 t/s |
| HQ | 2000 hp, armour 2 | 2200 hp, armour 3 |
| barracks / factory | 140 / 220 | 160 / 250 |

Hijack: range 5 tiles, cooldown 60 s, converts one visible enemy **worker**. If the target is out of range, the Cutout walks to it first.

Mining takes 6 s per trip. Four workers make about 290 (Hackers) or 360 (Suits) brass per minute on the small test map.

These numbers come from equal-cost fight tests plus the bot-vs-bot sweep. At equal cost, Hacker armies beat Suits armies, which offsets the Suits' +25 % income. Results with the self-test bot on district_one are in the final report and can be reproduced with `--balance`. Matches end in about 5–12 game minutes, and neither faction wins every seed. The bot is deliberately simple: 12 workers, 1–2 barracks and a factory, and it rallies at a staging point and attacks once its army is worth about 900 brass (600 after the first wave). Its outcomes are chaotic across seeds, which is what we want.

### Balance check against the AI lane's scripted bot (lead `c640755`)

Damage jitter is ±25 % (`rules.damage_jitter_pct`). The Enforcer is a heavier 2-pop unit, so the Suits field fewer, tougher infantry. Setup: `district_one`, scripted bot vs scripted bot at the same level, seeds 1–20, each faction pairing played from both seats. Win rates have 95 % Wilson CIs; lengths are in game minutes. Reproduce with `harness/batches/balance.json` and `harness/balance_report.py`.

| Level | Matchup (40 games) | Hackers win | Suits win | Mirror Hackers, P0 / P1 (20) | Mirror Suits, P0 / P1 (20) | Mean length H v S |
|---|---|---|---|---|---|---|
| normal | Hackers vs Suits | **55 %** (22, CI 40–69) | 45 % (18, CI 31–60) | 55 % / 45 % | 60 % / 40 % | 10.6 |
| hard | Hackers vs Suits | **95 %** (38, CI 83–99) | 5 % (2, CI 1–17) | 35 % / 65 % | 60 % / 40 % | 5.8 |

The data is tuned for `normal`, because that is the default opponent. Every mirror's seat split includes 50 % in its CI, so no seat bias shows up. `hard` is not balanced: no Enforcer stat set balances both levels against this bot. Normal and hard react in opposite directions, and results jump between neighbouring stat values. Two causes were tested and ruled out: comparing armies by unit count instead of pop, and hijack (hard is still 80–85 % Hackers with hijack off). Hard-level tuning is assigned to the AI lane.

## Performance

On an Apple M4, headless, the bench in the self-test (~120 entities with a large infantry and tank fight in the middle of the map, plus both economies) runs at about **4000–4500 ticks/s**. A full bot-vs-bot match runs at about 5000 ticks/s including the bots' `observe()` calls. `observe()` takes about 0.2 ms, and its JSON is about 5k chars mid-game.

## Known limitations

- Units do not block each other's pathing. Crowds rely on separation, so big blobs can briefly overlap.
- Only HQs accept brass. With no depots, workers at expansion nodes walk all the way home.
- The `submit()` result is provisional when the world changes before `apply_tick`. A failure at apply time appears in `observe().events`, not in the original result.
- Fog uses a 10-tick (0.5 s) cadence, so a unit can stay hidden for up to 0.5 s after entering vision.
