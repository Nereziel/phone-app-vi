# Vice Services

![Vice Services app icon](scripts/icons/vice_services.png)

A VISE Luau phone app for on-demand paid NPC services. Version 0.8 adds a medical callout with ambulance and medic blips.

## Installation

Copy this repository's `scripts/` tree into the VISE runner's `scripts/` directory, preserving the `lib/` and `icons/` subdirectories. Do not remove the upstream VISE libraries. Use VISE 0.5.0 with the native bridge, phone_app, npc_director, world_nav and the stock UI kit (ui_kit_draw.luau, ui_kit_font.luau and ui_kit_atlas.png). Vice Services does not require enable_overlay. Keep existing settings for other mods.

Open the in-game phone and select Vice Services. Use the phone toolkit's keyboard or controller navigation. Select Bodyguard, choose the duration and equipment, and order by bank. Arrival is automatic. The default price is $500 for ten minutes of active service. The in-game bank account is debited only after arrival; orders that fail before arrival are not charged.

## Medical

Order **Medical** outside near a road while injured. Stay within 5 m of your order location while the vehicle is identified. Wait on foot. The ambulance uses a red entity blip. A separate white blip follows the medic on foot. After parking, the medic approaches and stands beside you for four seconds. Moving out of range or entering a vehicle resets treatment progress. There is no custom treatment animation.

The script requests full health through the stock vise_helpers library and checks for an increase before charging $250 once. A failed or cancelled treatment costs nothing. A failed debit after healing is not retried. The medic tries to reboard the same ambulance and drive away. If the crew cannot return, the script releases its entities without deleting them. Road access, actual health changes, model availability, siren, blips and departure still require in-game verification.

Set medical_price and show_medical_blips in scripts/vice_services.luau. Requires vise_helpers, world_nav, npc_director and the guarded vehicle snapshot API. Search vise.log for "Vice Medical" to follow the dispatch stages.

## Chauffeur

1. Park outside. Stay in the car and order **Chauffeur** in Vice Services. The selected car is the one you occupy. Ownership is not verified. A following bodyguard needs a second passenger seat.
2. Select Relaxed, Normal or Express (target speeds 10, 15 or 21 m/s, subject to traffic). Confirm and exit the driver seat. The driver approaches on foot and boards. Leave the car stopped.
3. Once the driver takes the wheel, use **Board as passenger** within 12 m or enter manually. The bank charge ($350 for 20 minutes by default) requires both driver and customer to be seated. Cancel before activation or let the 90-second handoff expire without a charge.
4. Set a map waypoint on a reachable road. Select **Drive to waypoint**. The chauffeur waits up to 30 seconds for a following bodyguard to board, then stops the route without leaving the guard behind. Hiring an escort while a trip is already running also stops the car if the escort is not aboard. During handoff, the escort leaves one free passenger seat for the customer. This is a local seat-selection policy, not an engine-level reservation. Select **Wait here** in Bodyguard to travel without waiting. The driver updates the route when the destination changes by over 8 m. Removing the waypoint requests a stop.
5. **Stop and wait** brakes where the vehicle is. **Pick me up** requests a nearby road while you are outside on foot. Keep the vehicle within streaming range. **Dismiss** and expiry request a stop before the driver exits. The script never deletes your car.

Settings in scripts/vice_services.luau include chauffeur_price, chauffeur_duration (seconds) and show_chauffeur_blip. The driver uses an objective-color entity blip. The phone shows straight-line distance. The script retries a stalled drive twice before stopping. Navigation, braking, passenger entry, model availability, marker appearance and vehicle retention still need live verification. Reloading mid-trip can interrupt cleanup.

## Protection

Bodyguard and Backup share vcser_protection.luau. Both poll for damage and melee targets about every 150 ms, copy a bounded nearby-player NPC list every 450 ms when supported, and remember confirmed attackers separately for each victim for three seconds. When the customer leaves a backup zone, only evidence involving the customer is removed; remembered attacks against team members remain active until their own expiry. Saturated/unavailable lists and remote patrol posts use bounded closest-ped probes instead. The scanner checks the attacker against the customer and service members. Aiming at a bystander alone does not count. Customer threats take priority. Patrol members cover separate sectors and assign up to two nearest responders per target, leaving other members on patrol when possible. They use ally settings without joining the follow group.

Both services check the customer's immediate area about every 150 ms and cache the last wide candidate set. The proactive relationship policy can be disabled with `CONFIG.proactive_defense = false`; `CONFIG.defend_wanted_police = false` disables the wanted-level-only rule, while confirmed attacks still count. They can intervene before damage for relationship 4 within 8 m, relationship 5 within 18 m, or police within 22 m while wanted. These are maximum distances for sampled NPCs. Direct attacks take priority. Backup protects the customer only while both customer and target are inside the patrol zone. Members keep patrolling and defending themselves when the customer leaves.

The design draws on [Kerosene](https://github.com/ACDevkit/Kerosene/blob/HEAD/src/bodyguards.cpp) for threat memory and assignments and [WorldSmith](https://git.gtahub.st/WorldSmith/WorldSmithTrainerVI/src/branch/main/core/src/people.rs) for melee checks and target registration. Nearby probes are bounded. Check vise.log for "Vice protection v10 loaded". The loyalty watchdog checks explicit combat against the customer or a friendly target every 250 ms, clears the task, refreshes the alliance and pauses new assignments until the fight stops. Three recovery attempts within 30 seconds end the affected service; a stray hit or aiming alone does not count. The current player relationship group is excluded from threat selection, and existing targets are dropped immediately when they become friendly. These guards are inspired by [Kerosene's verified bodyguard research](https://kerosene.gg/research/peds/bodyguards/) and use the VISE 1.0.2.1 native profile. The watchdog is offline-tested; actual engine behavior still needs in-game verification. Task acceptance only confirms the script call. Verify the NPC response in game.

## Location and map

- A yellow blip follows the bodyguard. Smaller white blips follow individual backup members. Set CONFIG.show_guard_blips to false to hide personnel while keeping the patrol radius. Blips use world_nav and are removed on death, cancellation or service cleanup.
- Indoors, only walking is offered. Dispatch checks the interior again before vehicle creation. It probes walkable points roughly 7 m and then 4 m away, rejects occupied points and other interiors, and limits the height difference to 1.5 m. No suitable point means no charge. Walking activation requires matching interiors and a height difference of at most 1.8 m. These checks cannot guarantee a path through closed doors.
- Outdoors, vehicle arrivals require a road node within 22 m and 4 m vertically. Otherwise the guard walks. A vehicle already requested from the game cannot be recalled.
- Backup patrols require an outdoor zone, including when moving the zone. If the interior query fails, new orders are unavailable.

## Automatic arrival

| Mode | Auto selection weight | Model pool |
| --- | ---: | --- |
| Car | 60% | Impaler, Stanier G2, Asterope GZ, Intruder |
| Motorcycle | 30% | Sanchez, Esskey, Carbon RS, Lectro |
| Scooter | 10% | Boomazoom mobility scooter |
| On foot | Fallback or manual | Private security bodyguard |

The dispatcher chooses the category and a random starting model from its pool automatically. The phone no longer asks for an arrival vehicle. Vehicle models are checked through VISE. A road node is chosen away from the customer; if no usable vehicle/road is found, the dispatcher attempts a pedestrian arrival. Arrival can be cancelled before payment. The app displays the selected model and current AI state.

## Orders and pricing

Bodyguard, Backup and Chauffeur offer 10, 20 or 30 minutes. Bodyguard and Backup default to 10 minutes; Chauffeur defaults to 20 minutes. The base rate is proportional to duration, and Bodyguard equipment surcharges are flat per order:

| Equipment | Extra |
| --- | ---: |
| Standard | $0 |
| Armor | $300 |
| Rifle (availability-dependent) | $500 |
| Rifle + Armor (availability-dependent) | $800 |

The final quote is calculated from the selected options and copied to the order context. The exact quoted bank debit is attempted only when the service is ready. Gear fees are configurable. Backup still offers a meaningful patrol radius, Chauffeur a driving style, and Medical remains a single visit. All orders continue to use only the bank account.

## Bodyguard appearance and gear

Each order randomly starts from a curated roster of eight private-security and security-guard models, including three female variants. Before dispatch, VISE checks that the model is a valid ped in the running build. Set `CONFIG.model` to a specific model name or 64-bit key to disable random appearance. Clothing comes from the chosen model; individual clothing presets are not forced.

- Suitable existing pistols or SMGs are retained when ownership is confirmed. Otherwise the app requests the documented `lo_police_officer` collection. That collection has been observed to yield the Klose K17. The phone reports the best weapon read back from the ped, not a guessed grant.
- Standard equipment preserves native armor; the optional free supplementation chance defaults to zero. Premium Armor fills up to 90% of each supported zone, without reducing existing armor, and requires at least 80% of total supported capacity at activation. No capacity is invented, armor is not replenished in combat, and this does not guarantee a visible vest.
- Rifle orders try a validated high-end/tactical roster and require actual possession of a catalogued assault rifle. `CONFIG.rifle_loadout` can optionally specify an independently verified rifle collection (not an individual weapon spec). No reliable rifle collection or safe general-purpose Luau item-grant bridge is known here; the option is explicitly marked availability-dependent. If the requested rifle or armor cannot be confirmed, the order ends without a debit. The guard attempts to equip its owned rifle when engaging an enemy.
- Appearance, weapon and current armour value are shown on the order page. Unknown equipment is reported as unconfirmed.

## Protection behavior and reliability

- An escort more than 35 m from the customer prioritizes regrouping until it is within 18 m. Known different interiors or a vertical separation of over 3 m in the same interior also prioritize rejoining instead of combat. During catch-up, a stationary escort gets a fresh follow task after six seconds without a metre of movement. The check is suspended during combat and vehicle boarding; the NPC is never teleported. Boarding uses the vehicle’s reported passenger capacity instead of probing unsupported seat indices.
- **Wait here** records the guard's current post (or the position where the guard can safely leave a vehicle). The guard defends locally and returns to the post after combat; leaving the area does not automatically end a held order. **Follow me** clears the post and resumes escort.
- Armed bodyguard orders wait for confirmed weapon ownership before activation and bank debit. Failed equipment or alliance checks terminate the order without initiating a charge. An already boarded guard can activate even if the customer's vehicle starts moving.
- NPC spawn points are checked against nearby pedestrians, outdoor/interior status and navigable coordinates. Backup probes multiple rings and alternate spawn positions, and retries occupied positions before failing.
- Backup clears changed or out-of-zone combat assignments, returns members from interiors, and withdraws critically injured members toward their posts. Blocked patrol legs are replaced after six seconds without at least one metre of movement. Backup's default model roster excludes tactical law models; confirmed police NPCs are rejected before activation in both services. It does not follow the customer outside its zone. No automatic healing, replacement or invulnerability to enemy damage.
- New dispatches are serialized to reduce native create-queue contention; active services still run concurrently. Faction settings are read back; repeated alignment failures stop the affected service. Law behavior is set once per member; restoration of all engine-side flags is not verified.

## Backup - area security

Select **Backup** in the phone app, choose a duration and patrol radius (40, 60 or 90 m), and confirm. Default cost: $2,500 for 10 minutes. A team of four NPCs by default from the curated security roster is deployed at separated pedestrian positions in a fixed zone centred on the customer's location when the order is submitted. The app attempts to mark the radius on the map. This version deploys the team on foot; it does not dispatch a shared vehicle.

- The team patrols its assigned posts and engages confirmed attackers of the customer (while inside the zone) or team members, rather than neutral NPCs.
- If a guard or target leaves the boundary, the AI clears its combat task and issues a return-to-zone task. The engine can still temporarily carry NPCs across the boundary.
- The zone does not track the player. **Move zone here** explicitly relocates the centre to a nearby player position (within twice the current radius), if suitable posts exist.
- **Withdraw team** ends the service. No automatic replacement of lost members or automatic refunds after activation.
- The team is charged only when all four members are present in the zone and their equipment is confirmed (when armed is enabled). Cancelled or failed deployments are not charged.
- The chauffeur, bodyguard and one backup team can run simultaneously. Open any active service from the home menu to manage it independently.

Controls: arrow keys or D-pad to select; left/right to change duration, equipment or service options; Enter/A to confirm; Backspace/B to return. The app keeps orders running when the phone is closed.

### Phone input isolation

`scripts/lib/vcser_phone_input.luau` uses the documented frame-local `PAD::DISABLE_CONTROL_ACTION` calls for the game-menu, script-pad and frontend navigation families while the app is open. The raw toolkit input still drives the app. A launch press must be released before in-app navigation starts. On exit, suppression stops after navigation buttons are released (or immediately when the phone closes).

If a runner's stock phone still reacts to arrows or controller buttons, set `CONFIG.phone_input = "numpad"` in `scripts/vice_services.luau` and hot-reload. Use Num Lock and Num 8/2 for navigation, Num 4/6 for choices, Num 5 to select and Num 0 to return. This mode does not read shared phone arrows/Enter/Backspace or controller buttons and does not suppress stock phone controls. It assumes the runner does not separately map the numpad to phone navigation. The footer displays the applicable keys.

The home tile launches the app. Following [vise-trailer](https://github.com/bagelshootingvertigo/vise-trailer), the script draws game sprites into a 690 x 1206 render target and assigns it to the handset. The phone_app library handles row selection only. If the handset or its original display cannot be found within two seconds, the app closes and logs the failure without opening a HUD menu. Check vise.log for "Vice Services: phone target" and verify that Back restores the home screen and that navigation does not also move the stock selection.

## Behavior

- Dispatch, approach, park, exit, walk to customer, follow, catch up, protect, retreat, wait and passenger states.
- Periodic local threat detection prioritizes confirmed attackers, not arbitrary nearby NPCs.
- Attempts to board a stationary customer vehicle when a passenger seat is free. A boarding task gets six seconds before retrying an alternate seat; occupied seats, a changed vehicle, combat or departure cancel the attempt. No forced passenger entry.
- Follow me / Wait here controls, dismissal, service expiration and cleanup.
- Low-health retreat from confirmed threats.
- No invincibility, forced player vehicle entry, or global hostility changes.

The service interface is independent of the phone UI. Configuration for price, duration, optional fixed bodyguard model, loadout and armour chance is in `scripts/vice_services.luau`. Arrival model pools, personnel roster, weapon-name lookup and AI logic are in `scripts/lib/vcser_bodyguard_ai.luau`.

All project-owned modules in `scripts/lib/` use the `vcser_` prefix. Upstream VISE library names are unchanged.

## Payments

`scripts/lib/vcser_payments.luau` centralizes bank-only payments through the documented `VISE::_ADD_CASH` bridge (bank pathset `0x545AA73A`). All services charge the actual in-game bank account exclusively. There is no account selector or cash fallback, even if the player has sufficient cash on hand. The app shows the bank balance and the confirmed payment in the active service detail.

Funds are checked when the order is submitted and again before activation. A failed or cancelled dispatch does not initiate a debit. The adapter verifies the returned balance and never retries an uncertain debit, automatically switches accounts, or issues a blind refund. Read and debit are separate native calls; this is not an atomic transaction.

The bridge updates the game inventory balance and attempts to refresh the game's money display. It does not expose a documented BuckMe purchase-history interface. BuckMe balance refresh and transaction history must be tested separately in-game; no BuckMe ledger entries are fabricated by this app.

See [VISE cash API](https://github.com/letilav0/VISE/blob/main/core/include/vise/cash.hpp).

## Bodyguard crash diagnostics

If the game closes during a bodyguard order, preserve the runner's `vise.log` before restarting. `CONFIG.bodyguard_trace = true` logs dispatch stages, risky native calls and the NPC spawn callback. The last logged call is a clue, not proof of the fault: the engine can complete asynchronous requests later.

Vehicle dispatch no longer calls `VEHICLE::GET_CLOSEST_VEHICLE`, which was identified in the reported runner fault (handler RVA `0x04A824C0`). The `vcser_vehicle_spawn.luau` module uses `vcser_nearby.luau` to copy the nearby-vehicle script array using guarded `vise.memory.read` in the same tick. The parser follows the current VISE menu scanner: count at `+0x10` (64-bit), handles at `+0x28`. The older research notes describe a conflicting header; contradictory layouts are rejected. This matches the current [VISE scanner](https://github.com/letilav0/VISE/blob/main/plugins/vise-menu/src/scarlett_runtime.cpp), not a newly verified live trace. It captures the set of handles before `VISE::_CREATE_VEHICLE`, then looks for a unique new handle of the requested model close to the spawn point in two successive snapshots. Only then is the bodyguard spawned beside the new vehicle and placed in its driver seat. The dispatcher checks the seat before driving. Old handles, ambiguous matches, full lists, invalid layouts and excessive player movement are rejected. The nearby list is bounded and does not guarantee request ownership or detect every vehicle; the engine's create queue receives its usual placement radius. If snapshots or vehicle arrivals fail, the dispatcher falls back to walking. Set `CONFIG.bodyguard_vehicle_arrival = false` to disable vehicle arrivals. Requires the current VISE guarded memory API and the documented 1.0.2.1 nearby-array layout; not yet tested in-game. See [entity lifecycle](https://github.com/letilav0/VISE/blob/main/docs/re-deep/entity-lifecycle-1.0.2.1.md) and [nearby array layout](https://github.com/letilav0/VISE/blob/main/docs/re-deep/world-time-density-1.0.2.1.md).

For an isolated test, set `CONFIG.bodyguard_diagnostic = true` in `scripts/vice_services.luau`, then reload. Order Bodyguard while on foot in an open area. This exercises the basic pedestrian spawn and follow task with a fixed security model (or the configured model). It skips vehicle creation, boarding, gear changes and combat activation. The diagnostic ends on arrival and releases the test NPC without charging the bank. Set the option back to `false` for normal services. The diagnostic is not guaranteed crash-free and has not been tested in-game. The normal dispatch behavior and bank-only payments are unchanged.

## Offline checks

With Node.js and luau-web installed, run `node tests/services.mjs` from the repository root. Tests also exercise exact order quotes, premium equipment validation, menu option changes, insufficient funds, failed equipment without debit, and concurrent paid orders. Tests use simulated native responses, including fixed hold-post recovery, equipment readiness, injured patrol members, responder limits, regroup hysteresis, managed-array parsing, invalid handles, saturated lists and ambiguous vehicle matches. Verify interior IDs, spawn heights, blip visibility and cleanup in game.

## Compatibility and limitations

Targeted at the VISE 1.0.2.1 native ABI and current phone toolkit. The implementation uses documented model keys, script-tick native calls and aligned buffers. The full in-game behavior has not been tested. Routing, two-wheel driving, boarding, model appearance, gear acquisition and armour semantics need runtime verification. The scooter is a mobility scooter, not a confirmed stand-up kick scooter. Threat detection uses bounded nearby lists and local closest-ped probes, not a complete entity enumeration. The current managed-array layout still needs confirmation on the installed runner. Vehicle creation is asynchronous and returns no entity handle, so the dispatcher compares bounded before/after snapshots and confirms a unique new model/position match; ownership and late spawn cleanup cannot be guaranteed. Unused vehicles are released rather than deleted. Backup uses bounded closest-ped sampling, asynchronous local NPC creation, and coordinate tasks; patrol routing, radius blips, weapon readiness and engine behavior at the boundary still require in-game testing. Late asynchronous spawns cannot always be reclaimed by the upstream director. The custom PNG is used for the native app tile.

Upstream documentation: https://github.com/letilav0/VISE


Protection observation cache: Bodyguard and Backup share raw health/melee samples, attacker lookups and copied nearby-ped arrays only within one script tick. Each order owns its damage history, threats and patrol boundary. Remote or different-interior team members still use local probes; failed or saturated nearby arrays retain the fallback. No native pointer is cached.


### AI configuration

Edit `CONFIG` in `scripts/vice_services.luau` and reload the script outside an active order. Values are validated at order creation; defaults preserve the existing behavior. Distances are metres, timeouts seconds.

| Setting | Default | Accepted range |
|---|---:|---|
| `bodyguard_defense_radius` | 30 | 10–30 |
| `bodyguard_hold_radius` | 18 | 8–30 |
| `bodyguard_regroup_distance` / `bodyguard_regroup_resume` | 35 / 18 | 15–80 / 5–50 (resume at least 3 below regroup) |
| `bodyguard_lost_distance` / `bodyguard_lost_timeout` | 180 / 15 | 60–300 (at least regroup +20) / 5–60 |
| `bodyguard_stuck_timeout` / `backup_stuck_timeout` | 6 / 6 | 3–15 |
| `backup_team_size` / `backup_responders_per_target` | 4 / 2 | 2–6 / 1–team size |
| `hostile_defense_distance` / `unfriendly_defense_distance` | 18 / 8 | 0–25 / 0–15 |
| `police_defense_distance` | 22 | 0–25 |
| `retreat_health_percent` | 25 | 5–50 |

Zero ambient distances disable those proactive rules, never confirmed attacks. `backup_proactive_defense` and `backup_defend_wanted_police` optionally override the common flags; `nil` inherits them. The patrol radius remains the phone option, and the configured team price stays flat regardless of team size. Larger teams may need more time and suitable spawn positions; live performance is unverified.


AI task reporting: Backup counts accepted defense, patrol, return, retreat, alliance recovery and waiting tasks separately, including changes between threat scans. `CONFIG.show_ai_details = true` adds per-member task status and threat evidence in the phone; `*` marks remembered evidence. These are script task states, not proof of actual engine execution. Target selection uses strict threat tiers before assignment load and distance, with a 12 m equivalent-target retention preference.


### Order retirement and cleanup

An order whose player disappears or changes while its NPC director still has pending work is removed from active services immediately. It cannot bill or run service AI again. The director alone is ticked for up to 32 seconds to resolve queued NPC creation; new dispatches are blocked until retirement finishes. Confirmed late NPCs are released rather than deleted, and their event blocking is reset. This relies on the upstream director's `pending_count` API; it cannot guarantee recovery of native creations that appear after a timeout, unidentifiable queued vehicles, or entities created after script unload. Marker removals are isolated, and medical cleanup disables the siren and requests braking for a confirmed driver. Cleanup does not forcibly eject passengers from moving vehicles.
