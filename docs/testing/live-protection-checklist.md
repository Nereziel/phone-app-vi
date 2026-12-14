# Vice Services 1.0 live acceptance

All items below require the actual installed runner. Offline tests and Windows compilation do not count as live passes.

- [ ] Install the matching Windows artifact into a clean VISE 0.5.0 runner; check ASI initialization in vise.log.
- [ ] Missing ASI prevents new orders; restart with matching plugin restores availability.
- [ ] Open and close phone repeatedly; no stock-menu double navigation.
- [ ] Order Standard and Professional at 10/20/30 minutes, confirm actual weapon, max health, armor and exactly one bank debit.
- [ ] Check Tactical remains unavailable with no verified collection. Unsupported premium armor or rifle fails without charge.
- [ ] Outdoor car/motorcycle/mobility scooter at 50–55 m and pedestrian staging at 50–150 m; check real movement, seating and no native trampoline fault.
- [ ] Request Bodyguard and Backup from a reachable interior. Verify outdoor roadside staging, door/stair traversal, no close indoor spawn, correct floor, and no charge if unreachable.
- [ ] Bodyguard follows, waits at fixed post, regroups, boards an available passenger seat, refuses full/moving vehicle, returns after combat.
- [ ] Verify confirmed escort threats at 30–60 m, strong hostility up to 45 m and weak hostility up to 25 m; neutral NPCs stay ignored. Confirm distant fallback when the nearby list is unavailable or saturated and no combat outside the fixed Backup zone or held post. Check frame cost in dense crowds.
- [ ] Matching protocol v2 ASI required; old ASI cannot activate new orders. Confirm package accuracy/ability and friendly attack disabled, no perfect accuracy or infinite clips; cover and anti-flee behavior work with the installed runner.
- [ ] Native Buddy follows without repeated scripted movement; obstruct the guard and observe fallback after 1.5 s without progress, then handoff near player. Verify hold and Backup do not start following, and no global/protagonist state is changed.
- [ ] During a fight, verify uninterrupted shooting/cover/reload, bounded retries when idle, and recovery from unintended flight; check the 75/300 ms cadence in dense crowds and no friendly targets. Confirm explicit injury withdrawal still works despite anti-flee profile.
- [ ] Injury threshold and recovery; verify native AI actually survives reasonably without invulnerability.
- [ ] Confirm death of a paid bodyguard; one replacement, same quote, time paused, no new debit; second death ends.
- [ ] Order Backup indoors and outdoors; a distant SUV appears first, all four board before departure, the driver reaches an exterior road destination and stops before anyone exits. All four walk to separate posts before debit. Verify insufficient seats, blocked route and cancellation during vehicle creation or travel.
- [ ] Check maximum two responders per threat, fixed interior/floor when player leaves, no response to unrelated floors/interiors.
- [ ] Confirm loss of one member; surviving members patrol while replacement fills the original sector; no duplicate or charge.
- [ ] Move zone, cancel during arrival/replacement, dismiss, expire, player change, script reload, unstreamed actor.
- [ ] Kill the customer during initial vehicle creation, boarding, driving, active protection and replacement. Confirm all orders terminate, no extra debit or replacement, no new spawn submission, markers removed, groups restored and stopped-vehicle exit where possible. Confirm respawn cannot revive the old contract. Observe late creations and engine despawn (not guaranteed immediate deletion).
- [ ] Verify 50–55 m vehicle staging and 50–150 m pedestrian staging, including unavailable or saturated nearby list. Observe brisk car/SUV/motorcycle approach, slower last 25–28 m, traffic behavior and safe braking.
- [ ] Verify insufficient bank balance, ASI timeout, invalid model, inaccessible navmesh and ambiguous vehicle snapshots fail safely.
- [ ] Verify Chauffeur/Medical and stock libraries remain functional.
- [ ] Review vise.log for native faults, repeated debits, orphaned NPCs and stale task/marker cleanup.

Known limitations: no stable general-purpose item grant or transaction-history API; asynchronous spawn ownership remains inferred; health/armor support varies by model and runner. No live runner is available in this implementation environment.

- [ ] Focus on the active bodyguard within 5 m, both on foot; one native world prompt shows Stay here while following and Follow me while holding. Confirm both presses work repeatedly, and phone controls stay synchronized. Focus away, open phone, leave range/floor, enter a vehicle, expire/dismiss the order, replace the guard, die, or unload: the prompt must disappear and never issue a stale command. Normal NPC Greet/Threat remain unchanged; confirm no conflict with other world prompts. Dismiss remains phone-only.

- [ ] Block a pedestrian approach (including indoor stairs), free/occupied vehicle boarding and a team SUV/ambulance route. Observe two bounded retries on lack of displacement, no teleport, no duplicate spawn, no bank debit on failed initial dispatch. Verify moving detours, waiting for equipment/free seat, safe stopped exits and paid replacement behavior. Test in dense crowds with Bodyguard and all four Backup members active; use VISE profiling and compare frame times and detection latency to 1.0.4. No reduction of reaction radius, scan cadence or patrol boundary enforcement.

- [ ] Compare slow and fast service vehicles in open traffic: cruise requests use their estimates (fallback on invalid/unavailable native), no artificial performance boost, short-response final slowdown and chauffeur staged slowdown with hysteresis. Confirm styles stop for pedestrians/cars/lights and differ in lane changes/shortcuts as expected. Test indoor waypoint, elevated roads, distant/unstreamed waypoint, invalid roadside and actual curb clearance/parking. Confirm old driving task is cleared only when stopped, no motion while waiting for customer/guard, reboard resumes current waypoint, removed waypoint/Stop/dismiss/expiry/death never resume. Actual road selection and vehicle behavior remain unverified offline.

- [ ] Destroy only the engine of each owned service vehicle during dispatch or active chauffeur travel. Confirm two zero readings trigger failure, cosmetic damage and one transient/unknown reading do not, no route retry after confirmation, safe stopped exits and bounded cleanup. Bodyguard continues on foot; Backup does not activate or debit; Medical does not heal or debit after failed arrival and does not repeat paid treatment; chauffeur stops without repairing or deleting the customer's car. Check final per-service result and actual payment in phone and runner log. Exercise all services together, long sessions, native unavailable, reload, other VISE plugins and player death. Measure real FPS; offline mocks do not measure frame time.
