# Vice Services

![Vice Services app icon](scripts/icons/vice_services.png)

Vice Services 1.0.7 is a hybrid VISE phone app and required native Windows x64 ASI. It provides personal protection, fixed-zone security, chauffeur and medical callouts.

## Installation

Use VISE 0.5.0 on Windows x64. Download the **vice-services-windows-x64** artifact from a successful [Native ASI build](https://github.com/Nereziel/phone-app-vi/actions/workflows/native-build.yml). The ZIP contains matching scripts and plugins/vice_services.asi. A source archive alone cannot run 1.0.

Close the runner. Extract the ZIP and run install.cmd with the runner root directory, or double-click it and enter the directory. Use install.cmd "<runner-root>" --dry-run to preview. The installer copies only Vice Services files. Manual installation: copy vice_services.asi to plugins/ and the included scripts tree to scripts/. Keep the original VISE modules and UI kit. Vice Services does not require enable_overlay.

Open the in-game phone and select Vice Services. The app checks protocol v2 via VISE events before accepting an order. Older ASI builds are intentionally rejected; install matching scripts and binary. If unavailable, restart after installing both matching parts. All payments use the bank.

## Medical

Order **Medical** outside near a road while injured. Stay within 5 m of your order location while the vehicle is identified. Wait on foot. The ambulance uses a red entity blip. A separate white blip follows the medic on foot. After parking, the medic approaches and stands beside you for four seconds. Moving out of range or entering a vehicle resets treatment progress. There is no custom treatment animation.

The script requests full health through the stock vise_helpers library and checks for an increase before charging $250 once. A failed or cancelled treatment costs nothing. A failed debit after healing is not retried. The medic tries to reboard the same ambulance and drive away. If the crew cannot return, the script releases its entities without deleting them. Road access, actual health changes, model availability, siren, blips and departure still require in-game verification.

Set medical_price and show_medical_blips in scripts/vice_services.luau. Requires vise_helpers, world_nav, npc_director and the guarded vehicle snapshot API. Search vise.log for "Vice Medical" to follow the dispatch stages.

## Chauffeur

1. Park outside. Stay in the car and order **Chauffeur** in Vice Services. The selected car is the one you occupy. Ownership is not verified. A following bodyguard needs a second passenger seat.
2. Select Relaxed, Normal or Express. All three use the car's estimated maximum as the cruise task request; Relaxed omits lane-change and shortcut flags, Normal enables lane changes, Express also enables shortcut links. All request stops for cars, pedestrians and traffic signals. Confirm and exit the driver seat. The driver approaches on foot and boards. Leave the car stopped.
3. Once the driver takes the wheel, use **Board as passenger** within 12 m or enter manually. The bank charge ($350 for 20 minutes by default) requires both driver and customer to be seated. Cancel before activation or let the 90-second handoff expire without a charge.
4. Set a map waypoint. Select **Drive to waypoint**. The driver resolves it to an exterior road within 30 m and 4 m height difference, preferring a validated roadside candidate. A distant, unstreamed waypoint can use a coarse native route until the road is resolved; an unresolved near destination is rejected. The chauffeur waits for a following bodyguard to board. Select **Stay here** in Bodyguard to travel without waiting. If a required passenger leaves, the driver brakes and waits, then resumes the current waypoint after everyone reboards. Route changes over 8 m are resolved again. Removing the waypoint or selecting Stop clears the intent.
5. **Stop and wait** brakes where the vehicle is. **Pick me up** requests a nearby road while you are outside on foot. Keep the vehicle within streaming range. **Dismiss** and expiry request a stop before the driver exits. The script never deletes your car.

Settings in scripts/vice_services.luau include chauffeur_price, chauffeur_duration (seconds) and show_chauffeur_blip. The driver uses an objective-color entity blip. The phone shows straight-line distance. The script retries a stalled drive twice before stopping. It uses a 500 ms observation cadence, cached road targets, staged approach requests (18 m/s within 55 m, 9 m/s within 28 m, never above the vehicle estimate), and clears old driving tasks only while stopped. Roadside candidates are not guaranteed legal, unoccupied or reachable parking spots. Navigation, actual cruise speed, braking, roadside stopping, passenger entry, model availability, marker appearance and vehicle retention still need live verification. Reloading mid-trip can interrupt cleanup.

## Protection

Bodyguard and Backup share vcser_protection.luau. Both poll for damage and melee targets about every 150 ms (75 ms while known threats remain), copy a bounded nearby-player NPC list every 450 ms (300 ms during threats) when supported, and remember confirmed attackers for three seconds. Saturated/unavailable lists and remote patrol posts use bounded closest-ped probes instead. The scanner checks the attacker against the customer and service members. Candidate coordinates, interior, liveness, player classification and melee target are sampled once per scan and shared across protection orders within a single script tick; identical closest-ped probes share copied results. The owner is checked first, and equal/lower priority queries stop after evidence is found. Backup reuses member positions/interiors and enforces the two-responder cap without allocating a list per responder. Fresh damage polling, eligibility before combat tasks, zone checks and independent vehicle ownership snapshots are unchanged. No scan frequency or radius is reduced; actual frame-time improvement requires live profiling. Aiming at a bystander alone does not count. Customer threats take priority. Patrol members cover separate sectors and assign up to two nearest responders per target, leaving other members on patrol when possible. They use ally settings without joining the follow group.

Both services check the customer's immediate area about every 150 ms and cache the last wide candidate set. The proactive relationship policy can be disabled with `CONFIG.proactive_defense = false`; `CONFIG.defend_wanted_police = false` disables the wanted-level-only rule, while confirmed attacks still count. They can intervene before damage for relationship 4 within 25 m or relationship 5 within 45 m. Confirmed threats to an escort customer or guard are eligible within 60 m of either; held guards and Backup retain their fixed boundaries. Wanted-level-only police response is disabled by default (explicit opt-in). These are maximum distances for sampled NPCs, not guaranteed detection radii. The documented player-relative nearby list reaches about 50–66 m with at most 32 entries. When it is unavailable or saturated, wide scans supplement local probes with alternating cardinal/diagonal probes at 36 and 54 m around the customer. Direct attacks take priority. Backup protects the customer only while both customer and target are inside the patrol zone. Members keep patrolling and defending themselves when the customer leaves.

The design draws on [Kerosene](https://github.com/ACDevkit/Kerosene/blob/HEAD/src/bodyguards.cpp) for threat memory and assignments and [WorldSmith](https://git.gtahub.st/WorldSmith/WorldSmithTrainerVI/src/branch/main/core/src/people.rs) for melee checks and target registration. Nearby probes are bounded. Check vise.log for "Vice protection v9 loaded". Task acceptance only confirms the script call. Verify the NPC response in game.

## Location and map

- A yellow blip follows the bodyguard. Smaller white blips follow individual backup members. Set CONFIG.show_guard_blips to false to hide personnel while keeping the patrol radius. Blips use world_nav and are removed on death, cancellation or service cleanup.
- Indoors, Bodyguard walks from an outdoor roadside staging point 50–150 m away horizontally (prefers 58 m, probes more distant rings if required). If the customer enters a building before a vehicle is created, dispatch switches to the same outdoor approach. No close indoor spawn or teleport is used. Arrival requires matching interior IDs and a height difference of at most 1.8 m. The actual engine route through doors and stairs must be reachable; otherwise the order times out without payment.
- Outdoors, vehicle arrivals require a road node within 22 m and 4 m vertically. Otherwise the guard walks. A vehicle already requested from the game cannot be recalled.
- Backup accepts indoor and outdoor zones, including explicit relocation. Indoor posts are compact and separated, within the selected interior and floor; guards and threats in other interiors or on another floor are excluded. The initial Backup squad uses a shared SUV and disembarks at an exterior road node. Bodyguard pedestrian approaches and individual Backup replacements prefer roadside navmesh points and reject occupied ones. Only outdoor pedestrian approaches can fall back to a distant non-road point. If interior identification, safe staging or four patrol posts fail, the order ends without payment.

## Automatic arrival

Arrival watchdogs observe real displacement rather than repeatedly restarting native navigation. Bodyguard/Backup/medic pedestrian approaches retry after 6 seconds without at least 0.7 m movement; Bodyguard passenger boarding allows 8 seconds, chauffeur boarding 12 seconds. Vehicle approaches retry after 10 seconds without at least 1.5 m movement. Each continuous movement phase allows two retries; valid moving detours do not count as a stall. Bodyguard safely parks and continues on foot if the drive fails; an obstructed Backup arrival fails without charging (no silent pedestrian substitute). Other failed arrivals end without activating or charging. Existing global timeouts remain. No teleport, replacement spawn or seat override is added. Waiting for a customer to free a seat or waiting for gear at the destination is not treated as blocked movement.


| Mode | Auto selection weight | Model pool |
| --- | ---: | --- |
| Car | 60% | Impaler, Stanier G2, Asterope GZ, Intruder |
| Motorcycle | 30% | Sanchez, Esskey, Carbon RS, Lectro |
| Scooter | 10% | Boomazoom mobility scooter |
| On foot | Fallback or manual | Private security bodyguard |

The dispatcher chooses the category and a random starting model from its pool automatically. The phone no longer asks for an arrival vehicle. Vehicle models are checked through VISE. Bodyguard vehicle staging is 50–55 m from the customer to stay within the bounded nearby-vehicle snapshot area. Pedestrian staging is 50–150 m horizontally, preferentially roadside, with no near-player fallback. If no usable vehicle/road is found, the dispatcher attempts a distant pedestrian arrival. No camera-visibility guarantee is made. Arrival can be cancelled before payment. The app displays the selected model and current AI state. All Bodyguard, Backup, Medical outbound and Chauffeur route tasks read the actual vehicle's estimated maximum speed through the documented native. The earlier role speeds remain fallback values only when the estimate is missing or invalid. Response vehicles use the final 28 m approach band (at most 9 m/s), since the normal staging distance is only 50–55 m. All bands have 8 m exit hysteresis; slower vehicles are never requested to exceed their estimate. Response uses Express lane-change and shortcut flags with traffic/pedestrian stop flags. These are native task requests, not guaranteed measured speed; no vehicle power, handling or physics is modified. Ambulance departure after treatment keeps the existing low-speed wander task.

## Orders and pricing

| Package | 10 min | 20 min | 30 min | Maximum health factor |
| --- | ---: | ---: | ---: | ---: |
| Standard | $200 | $400 | $600 | 1.20 |
| Professional | $300 | $600 | $900 | 1.50 |
| Tactical (conditional) | $400 | $800 | $1,200 | 1.75 |
| Backup (4 members) | $800 | $1,600 | $2,400 | 1.35 per member |

Professional defaults to 10 minutes. Backup defaults to 60 m. Chauffeur retains its base price of $350 for 20 minutes, Medical $250 per visit. Quotes are immutable and activation is charged exactly once if confirmed. One replacement for confirmed death is included in each protection contract. During replacement the time is paused, no additional charge is made, and surviving Backup members keep their fixed sectors. A second loss has no free replacement. Missing handles are not proof of death; the service waits briefly before giving up. No automatic refunds or payments from cash.

Tactical is disabled until CONFIG.rifle_loadout is set to an independently verified collection; even then possession of an actual rifle must be confirmed. Professional and Tactical require supported armor capacity. No premium downgrade and charge. All rates are configurable in scripts/vice_services.luau.

## Bodyguard appearance and gear

Each order randomly starts from a curated roster of eight private-security and security-guard models, including three female variants. Before dispatch, VISE checks that the model is a valid ped in the running build. Set `CONFIG.model` to a specific model name or 64-bit key to disable random appearance. Clothing comes from the chosen model; individual clothing presets are not forced.

- Suitable existing pistols or SMGs are retained when ownership is confirmed. Otherwise the app requests the documented `lo_police_officer` collection. That collection has been observed to yield the Klose K17. The phone reports the best weapon read back from the ped, not a guessed grant.
- The required ASI applies a one-time bounded health profile and supported armor before activation. Maximum health is scaled up to 400 (higher native baselines are never reduced); the original health fraction is preserved. Standard/Backup target 50%/60% of supported armor, Professional/Tactical 90% and require at least 80% aggregate supported capacity. No invincibility, combat refills or guaranteed visible vest.
- Rifle orders try a validated high-end/tactical roster and require actual possession of a catalogued assault rifle. `CONFIG.rifle_loadout` can optionally specify an independently verified rifle collection (not an individual weapon spec). No reliable rifle collection or safe general-purpose Luau item-grant bridge is known here; the option is explicitly marked availability-dependent. If the requested rifle or armor cannot be confirmed, the order ends without a debit. The guard attempts to equip its owned rifle when engaging an enemy.
- Appearance, weapon and current armour value are shown on the order page. Unknown equipment is reported as unconfirmed.

## Protection behavior and reliability

- Bodyguard defaults to the engine Buddy companion link for ordinary on-foot following. When the verified link is unavailable, the distance stops closing for 1.5 seconds, the guard panics, or regroup is required, the existing explicit movement task is used; native following resumes once close again. Set `CONFIG.native_buddy_follow = false` to use the previous scripted movement. Hold, boarding, fixed zones and dispatch remain explicitly managed. Ambient non-temporary events remain blocked to preserve controlled threat selection.
- Both roles delegate combat and cover to the native engine, with target registration and bounded retries. A continuation that is already in combat or visibly shooting is not restarted; an unintended flee is cleared and retried on the normal task interval. This is observation-based recovery, not proof that the engine is aiming at the correct target. Injury withdrawal takes precedence; no forced seat ejection or global AI changes.
- The required ASI applies a one-time per-package combat profile: Standard ability 1 / accuracy 55, Professional 2 / 72, Tactical 2 / 82, Backup 2 / 65. It requests use of cover, best weapon, anti-flee and no charge, disables friendly attacks and perfect accuracy, and checks accuracy and friendly-attack flag read-back. Combat ability/attributes have no independently verified getter in the pinned SDK. Any failed profile dispatch/read-back prevents activation. No infinite clips, invulnerability or edits to story actors.

- An escort more than 35 m from the customer prioritizes regrouping until it is within 18 m. Boarding uses the vehicle’s reported passenger capacity instead of probing unsupported seat indices.
- **Stay here** records the guard's current post (or the position where the guard can safely leave a vehicle). The guard defends locally and returns to the post after combat; leaving the area does not automatically end a held order. **Follow me** clears the post and resumes escort.
- With the phone closed, focus on your active on-foot bodyguard within 5 m, on the same interior/floor. A single native world prompt shows **Stay here** while following, or **Follow me** while holding. It uses the documented interaction target and upstream `prompt_helpers`, not a global Greet/Threat label override. Other NPCs and stock dialogue stay unchanged. `Dismiss` remains phone-only; both movement commands also remain available in the phone. Set `CONFIG.bodyguard_world_commands = false` to disable the world prompt. If the focus native or prompt is unavailable, use the phone. Actual prompt placement/button conflicts and rearming are live-test items.
- Armed bodyguard orders wait for confirmed weapon ownership before activation and bank debit. Failed equipment or alliance checks terminate the order without initiating a charge. An already boarded guard can activate even if the customer's vehicle starts moving.
- NPC spawn points are checked against nearby pedestrians, outdoor/interior status and navigable coordinates. Backup probes multiple rings and alternate spawn positions, and retries occupied positions before failing.
- Backup clears changed or out-of-zone combat assignments, returns members to the assigned interior/floor or outdoor zone, and withdraws injured members toward their posts. It does not follow the customer outside its zone. One confirmed-death replacement is included per paid team; no automatic healing or invulnerability to enemy damage.
- New dispatches are serialized to reduce native create-queue contention; active services still run concurrently. Faction settings are read back; repeated alignment failures stop the affected service. Law behavior is set once per member; restoration of all engine-side flags is not verified.

## Backup - area security

Select **Backup** in the phone app, choose a duration and patrol radius (40, 60 or 90 m), and confirm. Default cost: $800 for 10 minutes. A team of four NPCs arrives together in a randomly selected SUV (Cavalcade XL, Granger 3600LX, Landstalker XL or Aleutian). The vehicle is created at a road node 50–55 m from the customer. After confirming the new vehicle and three available passenger seats, the squad is created at separated outdoor boarding points and seated. The driver takes a distinct exterior road destination near the fixed zone. Only after parking and confirming that all four members have exited do they walk to their assigned posts. The fixed zone is centred on the customer's location when the order is submitted, including its interior and floor. All four members must reach their posts and confirm equipment before the bank debit and countdown. Indoor posts use compact patrol loops rather than outdoor sector distances. The app attempts to mark the radius on the map. The initial squad requires a suitable vehicle and reachable exterior route. Failure, cancellation or inadequate seating ends the order without a debit; there is no silent pedestrian fallback. A single replacement member still approaches on foot from a distant outdoor staging point.

- The team patrols its assigned posts and engages confirmed attackers of the customer (while inside the zone) or team members, rather than neutral NPCs.
- If a guard or target leaves the boundary, the AI clears its combat task and issues a return-to-zone task. The engine can still temporarily carry NPCs across the boundary.
- The zone does not track the player or follow them between interiors. **Move zone here** explicitly relocates the centre and interior to a nearby player position (within twice the current radius), if suitable posts exist.
- **Withdraw team** ends the service. One confirmed-death member replacement is included; no automatic refunds after activation.
- The team is charged only when all four members have reached their assigned posts (within 4 m and on the correct floor) and their profiles and equipment are confirmed. Cancelled or failed deployments are not charged.
- The chauffeur, bodyguard and one backup team can run simultaneously. Open any active service from the home menu to manage it independently.

Controls: arrow keys or D-pad to select; left/right to change duration, equipment or service options; Enter/A to confirm; Backspace/B to return. The app keeps orders running when the phone is closed.

### Phone input isolation

`scripts/lib/vcser_phone_input.luau` uses the documented frame-local `PAD::DISABLE_CONTROL_ACTION` calls for the game-menu, script-pad and frontend navigation families while the app is open. The raw toolkit input still drives the app. A launch press must be released before in-app navigation starts. On exit, suppression stops after navigation buttons are released (or immediately when the phone closes).

If a runner's stock phone still reacts to arrows or controller buttons, set `CONFIG.phone_input = "numpad"` in `scripts/vice_services.luau` and hot-reload. Use Num Lock and Num 8/2 for navigation, Num 4/6 for choices, Num 5 to select and Num 0 to return. This mode does not read shared phone arrows/Enter/Backspace or controller buttons and does not suppress stock phone controls. It assumes the runner does not separately map the numpad to phone navigation. The footer displays the applicable keys.

The home tile launches the app. Following [vise-trailer](https://github.com/bagelshootingvertigo/vise-trailer), the script draws game sprites into a 690 x 1206 render target and assigns it to the handset. The phone_app library handles row selection only. If the handset or its original display cannot be found within two seconds, the app closes and logs the failure without opening a HUD menu. Check vise.log for "Vice Services: phone target" and verify that Back restores the home screen and that navigation does not also move the stock selection.

## Behavior

- Dispatch, approach, park, exit, walk to customer, follow, catch up, protect, retreat, wait and passenger states.
- Periodic local threat detection prioritizes confirmed attackers, not arbitrary nearby NPCs.
- Attempts to board a stationary customer vehicle when a passenger seat is free.
- Follow me / Stay here controls, dismissal, service expiration and cleanup.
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

Vehicle dispatch no longer calls `VEHICLE::GET_CLOSEST_VEHICLE`, which was identified in the reported runner fault (handler RVA `0x04A824C0`). The `vcser_vehicle_spawn.luau` module uses `vcser_nearby.luau` to copy the nearby-vehicle script array using guarded `vise.memory.read` in the same tick. The parser follows the current VISE menu scanner: count at `+0x10` (64-bit), handles at `+0x28`. The older research notes describe a conflicting header; contradictory layouts are rejected. This matches the current [VISE scanner](https://github.com/letilav0/VISE/blob/main/plugins/vise-menu/src/scarlett_runtime.cpp), not a newly verified live trace. It captures the set of handles before `VISE::_CREATE_VEHICLE`, then looks for a unique new handle of the requested model close to the spawn point in two successive snapshots. Only then is the bodyguard spawned beside the new vehicle and placed in its driver seat. The dispatcher checks the seat before driving. Old handles, ambiguous matches, full lists, invalid layouts and excessive player movement are rejected. The documented nearby list has approximately 50–66 m reach and can miss entities even in that range. Vehicle staging deliberately stays at 50–55 m; only pedestrian staging can probe up to 150 m. The nearby list is bounded and does not guarantee request ownership or detect every vehicle; the engine's create queue receives its usual placement radius. If snapshots or vehicle arrivals fail, the dispatcher falls back to walking. Set `CONFIG.bodyguard_vehicle_arrival = false` to disable vehicle arrivals. Requires the current VISE guarded memory API and the documented 1.0.2.1 nearby-array layout; not yet tested in-game. See [entity lifecycle](https://github.com/letilav0/VISE/blob/main/docs/re-deep/entity-lifecycle-1.0.2.1.md) and [nearby array layout](https://github.com/letilav0/VISE/blob/main/docs/re-deep/world-time-density-1.0.2.1.md).

For an isolated test, set `CONFIG.bodyguard_diagnostic = true` in `scripts/vice_services.luau`, then reload. Order Bodyguard while on foot in an open area. This exercises the basic pedestrian spawn and follow task with a fixed security model (or the configured model). It skips vehicle creation, boarding, gear changes and combat activation. The diagnostic ends on arrival and releases the test NPC without charging the bank. Set the option back to `false` for normal services. The diagnostic is not guaranteed crash-free and has not been tested in-game. The normal dispatch behavior and bank-only payments are unchanged.

## Offline checks

With Node.js and luau-web installed, run `node tests/services.mjs` from the repository root. Tests also exercise exact order quotes, premium equipment validation, menu option changes, insufficient funds, failed equipment without debit, and concurrent paid orders. Tests use simulated native responses, including fixed hold-post recovery, equipment readiness, injured patrol members, responder limits, regroup hysteresis, managed-array parsing, invalid handles, saturated lists and ambiguous vehicle matches. Verify interior IDs, spawn heights, blip visibility and cleanup in game.

## Compatibility and limitations

Targeted at the VISE 1.0.2.1 native ABI and current phone toolkit. The implementation uses documented model keys, script-tick native calls and aligned buffers. The full in-game behavior has not been tested. Routing, two-wheel driving, boarding, model appearance, gear acquisition and armour semantics need runtime verification. The scooter is a mobility scooter, not a confirmed stand-up kick scooter. Threat detection uses bounded nearby lists and local closest-ped probes, not a complete entity enumeration. The current managed-array layout still needs confirmation on the installed runner. Vehicle creation is asynchronous and returns no entity handle, so the dispatcher compares bounded before/after snapshots and confirms a unique new model/position match; ownership and late spawn cleanup cannot be guaranteed. Unused vehicles are released rather than deleted. Backup uses bounded closest-ped sampling, asynchronous local NPC creation, and coordinate tasks; patrol routing, radius blips, weapon readiness and engine behavior at the boundary still require in-game testing. Late asynchronous spawns cannot always be reclaimed by the upstream director. The custom PNG is used for the native app tile.

Upstream documentation: https://github.com/letilav0/VISE

## Native build and verification

The ASI uses VISE SDK v0.5.0 public event and native APIs; no direct engine pointer writes or guessed async item tokens. The SDK can be downloaded from the official v0.5.0 release. Configure with cmake -S native -B build/native -A x64 -DVISE_DIR=<SDK config directory>, build Release and run ctest --test-dir build/native -C Release --output-on-failure. GitHub Actions verifies the SDK checksum, compiles the ASI, runs native and Luau tests, executes the SDK offline host, tests the installer and packages matching files.

Offline verification is not a live playtest. See docs/testing/live-protection-checklist.md for runner acceptance. Existing async spawn matching can still confuse same-model ambient entities or leave a late creation. The ASI checks type/model and health before mutation; it cannot prove spawn request ownership. The native profile may be refused if an installed runner rejects a call, or if armor capacity is absent. In those cases the order does not activate. No verified arbitrary rifle grant or BuckMe transaction-history API is implemented. Reloading scripts ends in-session orders, and paid contracts are not persisted across reloads. Actor health/armor and combat profiles are applied once and are not restored to an exact original state when released; the engine owns released actors. Native Buddy behavior, autonomous cover and anti-panic settings require live verification, especially explicit injury withdrawal.

## Owner loss and cleanup

Player death, an unavailable player or a player-handle change terminates every order, including arrivals and replacements. New payment, replacement, movement/combat dispatch and queued phone commands are blocked. Existing markers are cleared, bodyguard group/buddy links and protection relationships are restored where the entities remain valid, and drivers are asked to brake and exit only while stopped. An accepted vehicle/pedestrian creation is observed for a bounded period; the shared lease blocks new orders until cleanup finishes (maximum 35 seconds). The pinned VISE 0.5.0 Director adapter drops pending model-streaming requests without submitting them and drains only the already accepted wait-ped stage. If its internal structure changes, it falls back to release cleanup without advancing new requests. A respawn never reactivates a cancelled contract. No automatic refund after activation.

The engine does not expose a definitive created-entity handle or cancellation of an accepted creation. Cleanup releases tracked entities to world control instead of force-deleting potentially unrelated ambient vehicles or NPCs. Disappearance is therefore governed by the engine's population manager, and a late or unobservable creation can remain in the world. This is intentional to avoid unsafe deletion and native faults. No live runner verification has been performed.

## Vehicle damage and service diagnostics

Service vehicles use the documented normalized engine-health getter (0–1) at most twice per second per vehicle. Two consecutive valid zero readings confirm engine failure. Invalid or unavailable data is not treated as damage; existing arrival watchdogs still handle immobility. Bodyguard parks and walks from the stopped vehicle. Backup brakes and attempts to exit all four members before failing without a debit. Medical aborts before treatment if its ambulance fails en route; after confirmed treatment it does not repeat healing or payment. Chauffeur brakes, clears the route and exits without modifying the customer's car. Cleanup is bounded; a timed-out exit is reported rather than forcing occupants out of a moving vehicle. Other damage (e.g. tyres, blocked wheels) is handled only by existing movement watchdogs. No repairs, replacement vehicles, or new phone actions. The last completed/failed order per service is shown on its confirmation screen with the amount actually charged. The runner log records the order sequence, state, phase, payment and reason; these four in-memory summaries reset on reload. Actual concurrent-service performance and other-plugin compatibility still require runner testing.
