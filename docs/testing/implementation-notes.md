# Implementation notes — hybrid protection

Branch: vice-services-1.0. Base: 82014b4c61344d78a9eb946bec2ca4a5946fbbdf.

- Task 1: package prices and simplified checkout implemented; quote test failed against old pricing, then offline suites passed.
- Task 2: contract manager and replacement flow implemented; bodyguard checkout tests and fixed-sector Backup tests added. Missing actors are not considered confirmed deaths.
- Task 3: checked actor profile + mandatory VISE event handshake; stale/duplicate replies and timeout cancellation covered.
- Task 4: shared injury hysteresis and task scheduler, per-tick pedestrian snapshot cache, preserved existing role-specific protection logic.
- Task 5: native C++20 source, bounded session queue, exact ABI profile setters and read-back, Windows CI build/offline host, portable and mock-native tests.
- Task 6: package/install workflow and live acceptance checklist.

Rulings: user explicitly accepted mandatory ASI; new orders refuse without heartbeat. Tactical is disabled by default because arbitrary item grant is not verified. Profile health/armor is applied once, not automatically refilled or restored after release. Held replacement retains its post but refuses if the customer is over 60 m away. Backup replacement waits for a pending spawn to drain; no claim of perfect asynchronous ownership. Existing active orders can continue if ASI goes offline; new orders and profile dispatch require it. Existing Medical treatment-before-debit behavior remains, as it is separate from protection and avoids blind retry.

Environment: local network/git clone and Windows compiler unavailable; isolated GitHub branch and GitHub Actions used instead of local worktree. No separate subagent available; author self-review only. Tests and compilation are not live runner verification. Main remains untouched.

## 1.0.1: distant arrivals and interior patrols

Ruling: retain the verified vehicle snapshot bounds rather than extending unverified native ownership detection. Bodyguard vehicles stage 32–37 m away; pedestrian approaches use exterior roadside navmesh points 32–65 m away. Backup walks from exterior staging, including replacements; no shared team vehicle is added. Indoor patrols use compact posts in the same interior/floor. No fallback that spawns inside the building or next to the player. If navigation cannot reach the order, it fails without a new debit. Offline tests simulate positions and interior IDs, not actual door traversal.

## 1.0.2: shared Backup SUV

Initial Backup deployment requires a four-seat vehicle, selected from the verified SUV model catalog and checked for actual passenger capacity. The existing bounded before/after snapshot mechanism identifies the created car. Squad members board on the exterior, travel together to a distinct road destination, exit only when stopped and continue on foot to the fixed posts. Failed initial vehicle deployments do not silently become pedestrian deployments. The individual included replacement remains a distant pedestrian approach. Native vehicle ownership is still inferred from snapshots, and driving and indoor pathfinding require live acceptance. Mock regressions cover the complete trip, inadequate capacity, occupied seats and cancellation while creation is pending.

## 1.0.3: owner-loss termination and more distant, brisk arrivals

Vehicle staging uses a conservative 50–55 m range because the VISE player-relative vehicle list has documented reach around 50–66 m, and the request provides no owned handle. Pedestrians probe 50–150 m, preferring a nearer exterior point. Car/SUV cruise target 18 m/s, motorcycle 19 m/s, existing mobility scooter 5 m/s, reduced approach speed and unchanged braking. Owner loss enters a terminal drain state for every service, clears markers, cancels native profile requests, retains the spawn lease for bounded observation, and blocks further payment, movement policy and replacement. The 0.5.0 Director pending-stage adapter discards unsubmitted model streaming work rather than allowing a normal tick to submit it; changed/unknown layouts fail closed. Cleanup releases rather than forcibly deletes inferred entities. Actual disappearance and distant streaming remain unverified in-game.

## 1.0.4: native companion movement and combat profiles

Ruling: retain the existing contract and bounded threat policy. Prefer the verified Buddy link for on-foot escort movement; fall back after 1.5 s without progress or on lost link/panic, and hand back near the customer. Keep ambient blocking and Backup fixed sectors; do not attach the Backup squad to the player group. Native combat runs without task resets while the same target is engaged or the actor is firing. Panic recovery is bounded by the existing scheduler. Known threats shorten polling to 75/300 ms. The required ASI protocol is bumped to v2 and applies one-time package ability/accuracy and documented combat flags with available read-back. Preserve explicit injury withdrawal and avoid perfect accuracy, infinite clips, god mode, protagonist mutations and direct memory writes. Accuracy and the friendly-attack flag are read back; other combat flag/ability setters only have invocation status. Released actors may retain enhanced profiles. Native navigation, cover, target identity during shooting, injury behavior and real reactivity remain live acceptance items.

## 1.0.4: contextual bodyguard world command

One entity-bound standalone interaction via the upstream VISE prompt helper, gated by the documented interaction target handle, active contract, 5 m range, same floor/interior, both on foot and closed phone. Use the existing set_mode handler; display only the opposite of the current mode, no separate dismiss prompt or stock label mutation. Check removal and avoid issuing from stale or unlabeled IDs. The phone remains available if the native UI is unsupported. Real UI placement, control conflicts and repeat presses require a live test.

## 1.0.5: movement watchdog and bounded observation reuse

Initial Bodyguard, Backup (including a replacement), Medical and chauffeur movement phases use measured displacement and a two-retry budget per continuous intent. Foot threshold 0.7 m / 6 s, boarding 8/12 s, vehicle 1.5 m / 10 s. Driving detours are not classified as stalls; overall role timeouts remain. No teleport or extra spawns. Bodyguard stops before walking; Backup remains vehicle-first and refuses blocked dispatch without debit. Protection scans memoize read-only candidate fields and identical closest-ped probes for the current tick, check the owner first, and avoid repeated melee queries. Active Backup reuses member positions and interior IDs and avoids allocating filtered lists per responder. Damage observations, boundary enforcement and vehicle ownership snapshots stay fresh. Mock call-count checks do not prove live frame-time improvement.

## 1.0.6: adaptive native driving and Smart Chauffeur

One shared vcser_driving module validates the documented vehicle-specific speed estimate (finite positive <=134.112 m/s), otherwise uses the previous per-role fallback. All route tasks use verified driving flag combinations; no global limit or handling mutation. Chauffeur has 55/28 m approach bands, short response routes have only 28 m, both have 8 m hysteresis. Road destination lookup validates exterior, distance and elevation, and prefers the documented roadside candidate; distant unstreamed waypoints use coarse native routing until the exterior node is resolved. Preserve current route while a required passenger is missing, but require a confirmed stopped car and successful native task-clear invocation before resuming; explicit stop, removed waypoint, dismissal and expiry clear intent. Keep native route control, 500 ms observation, existing contract/price and two-retry watchdog. Roadside accessibility/occupancy, actual speed, native task clearing and frame-time behavior need live verification. The post-treatment ambulance wander remains low speed.

## 1.0.7: service vehicle resilience and last result

Use normalized engine health documented by VISE v0.5.0; sample at 0.5 s, require two valid consecutive zero readings for the same handle, treat missing or invalid values as unknown. Confirmed engine failure is terminal for that vehicle, not repaired or respawned. Bodyguard parks then walks, Backup aborts after bounded safe exit, Medical terminates with siren off, Chauffeur clears route and leaves only stopped. Other immobility falls back to existing movement watchdog. Per-service last result retains sequence/state/phase/reason/actual payment only for session lifetime; no new controls or external logging. Concurrent contract test models 20 minutes in simulated time. Red test 8f970f948421e0dd612157f8e9ac131875a26801 (run 49298000694) reproduced missing Backup fault handling. Real-world runner behavior and compatibility remain unverified.

- Follow-up self-review: a confirmed or suspected engine fault during chauffeur handoff must revoke `canBoard` before any early return. A queued boarding command also checks the dispatch permission. RED run 49298495758 reproduced the stale flag; the test additionally checks result visibility and a post-treatment ambulance failure.
