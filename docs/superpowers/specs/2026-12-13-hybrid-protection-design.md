# Vice Services 1.0 — Hybrid protection design

Status: implementation in vice-services-1.0 branch. User approved required ASI; this supersedes the earlier optional-plugin proposal. Live acceptance is still required.
Baseline: Vice Services 0.9, commit ce3bded902148056accf1b6e9055cf5399db243d.

## Intent

Sell a reliable period of personal or area protection, not an expendable spawned NPC. Keep ordering simple, lower the cost, improve survival and coordination, and avoid additional crash-prone native calls. Maintain the existing phone display, automatic arrival, bank-only payments, Chauffeur and Medical.

## Approaches

1. Continue growing each existing Luau AI independently. Fast but duplicates decision, lifetime, task and recovery logic.
2. Share a protection runtime and contract manager in Luau; use a small required VISE SDK ASI for engine-facing profile setup and diagnostics. Selected design: retains the existing UI, script reload and compatibility while isolating native operations and making the policy testable.
3. Rewrite the entire application as a native plugin. Rejected: the phone, order rules and decision policies do not need C++; a full rewrite creates more platform and lifecycle risk.

An ASI is not an automatic solution to an undocumented game API. The public SDK permits native invocation and cross-plugin events; it does not expose a general safe asynchronous item-task token or spawn-result ownership API. No guessed task tokens, hard-coded engine function addresses, custom hooks or borrowed internal runtime code are part of this design.

## User experience and pricing

The existing phone home page lists Bodyguard, Backup, Chauffeur and Medical. Select a service, duration and the relevant service package. Confirm exactly one bank payment. Never offer an arrival vehicle selector. Show the total, bank balance, dispatch/active status, remaining time and replacement availability. Maintain separate active order pages.

| Package | Price per 10 active minutes | Equipment commitment |
| --- | ---: | --- |
| Standard bodyguard | $200 | Confirmed suitable weapon, basic protection |
| Professional bodyguard | $300 | Confirmed weapon and supported body armor |
| Tactical bodyguard | $400 | Confirmed assault rifle and supported body armor |
| Backup team | $800 | Four individually armed security NPCs |

Durations: 10, 20, 30 minutes. Bodyguard defaults to Professional for 10 minutes; Backup defaults to 60 m and 10 minutes. Prices are proportional to duration, not a base fee plus equipment surcharges. Quote once and copy the quote into the order. The existing Chauffeur rate/style and one-visit Medical remain unchanged. Configuration can override the rates.

Tactical is availability-dependent. Do not offer a paid rifle package unless an independently validated collection/provider is configured or a supported native model can supply the requested rifle; actual ownership must still be confirmed before payment. A failed premium order must not silently downgrade and charge the higher price. If no verified rifle path is available, show Tactical unavailable, not an apparently functional purchase. Standard and Professional remain usable without Tactical.

## Contracts, billing and replacements

Order states: queued -> dispatching -> active -> replacing -> active -> ending -> ended. Initial failures and cancellation before activation end without debit. Explicit payment-confirmed state is distinct from the NPC state. Initial debit uses the exact immutable quote and bank-only adapter. No debit for replacement, no retry after an uncertain native debit. An active order counts down using script time; no elapsed-time charge while waiting for initial arrival or a replacement.

Each protection order includes one replacement allowance (one NPC, not four). For a bodyguard confirmed dead, release the previous actor and request a replacement with the same package and remaining time. For Backup, replace one confirmed dead member at that member's fixed patrol sector; remaining members keep patrolling and defending. No extra payment. Decrement the allowance when a replacement request is accepted, not repeatedly on subsequent ticks. Replacement queue wait <=30 s, replacement dispatch <=120 s for Bodyguard or <=85 s for Backup. After failure, a surviving Backup continues at reduced strength; an order with no survivors ends visibly. No endless free respawn loop.

A missing/unstreamed handle is not proof of death. Do not create a duplicate in response to a transient missing handle, player switch, native failure, or reload. Attempt bounded reacquisition (30 s) with existing valid references; if unavailable, end safely or keep surviving Backup members. Never respawn after dismissal or expiry. Preserve the selected Hold command, zone, price, owner, remaining time and replacement allowance across an in-session replacement. If the owner changes or dies, end safely without further charges. No automatic cash refund in this version: the current read/debit/credit interface is not atomic; display the ending reason and unused time rather than promise a refund that may duplicate money. BuckMe transaction-history writes remain out of scope without a verified API.

At most one spawn-producing dispatch in flight, shared by new orders and replacements. Active services remain concurrent. Initial user requests may be queued or show a short wait rather than overlap native create queues. A cancelled accepted request drains through its bounded timeout before the lease is released where the native API allows; no new spawn while cancelling. Do not delete unproven ambient entities. Late creations and imperfect snapshot ownership remain upstream constraints.

## Actor setup and survivability

Profile defaults: Standard max-health factor 1.20, Professional 1.50, Tactical 1.75, Backup 1.35. Apply once to a validated newly assigned security NPC before activation, preserving its original health fraction rather than healing an already damaged actor. For a sane positive baseline B, target max = max(B, min(400, floor(B * factor + 0.5))). Never reduce a higher native baseline. Read actual values back and use actual max health for AI thresholds. Standard and Backup may use supported armor capacity at 50% and 60% respectively; Professional and Tactical target 90% of supported zone capacity and require at least 80% aggregate supported capacity, with capacity >0. Never invent armor capacity, force a visible outfit, refill armor in combat or make guards invincible. A failed health enhancement may use native baseline only if verified unchanged; a failed guaranteed weapon/armor check blocks the premium payment.

Use verified weapon-spec ownership checks; weapon-spec hashes are not loadout collection IDs. Keep the existing documented police-officer collection for suitable ordinary weapons. For Tactical use a proven rifle grant/collection or genuine native roster equipment, read back ownership and fail safely if unavailable. No unlimited ammo, headshot immunity, damage cancellation or arbitrary health writes.

## Shared AI runtime

Modules stay under scripts/lib with the vcser_ prefix.

- vcser_service_manager.luau owns contracts, timers, payment, spawn leases, cancellation, replacement and observable status. The phone renders state and submits commands; it does not run independent lifetimes.
- vcser_actor.luau owns checked entity handles, observations, one-time profile setup and readiness; vcser_native_bridge.luau owns ASI handshake, request correlation and safe fallback.
- vcser_ai_runtime.luau owns a per-actor intent (kind, target/goal, revision), command timing, retries, hysteresis, and cleanup. Use one task arbiter per actor. Existing vcser_protection.luau becomes shared evidence/relationship policy and bounded candidate cache; vcser_nearby.luau, vcser_road.luau and existing navigation/vehicle helpers remain adapters.
- vcser_bodyguard_ai.luau and vcser_backup_ai.luau own role-specific priorities. Both use the same actor observations and task arbiter. The services return explicit readiness, running, unavailable, confirmed-loss, cancelled or completed results. An action can only be issued while a valid actor is owned by a live order.
- vcser_order.luau owns deterministic package quotes. vcser_payments.luau remains the only money writer.

Observation/evidence polling: about 150 ms for damage/combat evidence; wide sampling no more than once per 450 ms per eligible local area, cache per tick and share across services when the same player scan is needed. Boundary/death checks remain prompt. Exclude customer, other paid personnel, player characters and friendly actors. Confirmed attacks on the customer/team outrank uncertain hostility. Default no automatic attack on neutral police solely for wanted level; retain an explicit opt-in policy for that behavior. Preserve self-defense inside the assigned area. Do not treat aim at unrelated bystanders as an attack.

Task arbiter: unchanged intent is not reissued on every observation. Refresh movement/attack tasks only after the configured task interval or verified failure; clear incompatible tasks once when an intent changes. Avoid group/buddy behavior overriding combat, return-to-post or boarding. Restore only order-owned links and settings when releasing actors. Keep intent, threat memory and task outcome separate. Missing or failed observations must not be interpreted as confirmed threat/death.

### Bodyguard

States/intent priorities: dispatch, ready/follow, wait at post, board/ride/exit, alert, defend, recover/regroup, injured fallback, ending. Follow naturally and return to customer when separated >35 m until <=18 m. Hold uses a fixed post and a local 18 m defense radius; return to it after combat. Do not automatically teleport, steal a vehicle, force an occupied seat or eject someone from a moving vehicle. When no seat is free, wait or follow safely on foot; allow regroup after the customer stops. If separated or in an incompatible interior, recover with bounded attempts rather than issue repeated impossible tasks. Use native combat behavior for cover where supported; no unverified explicit cover native.

At health <=40% enter injured mode, prefer disengagement/recovery near a safe reachable anchor rather than continued pursuit. Exit injured mode only when health >=55% or the actor is replaced. Do not heal on each transition; ordinary engine behavior may heal if supported. At a fixed post remain inside the allowed area. A direct imminent confirmed attack can still be handled defensively without cancelling the injured state. Normal escort and pre-combat priorities resume once safe.

### Backup

Four members, separate persistent posts/sectors in a fixed outdoor 40/60/90 m radius. The team's role coordinator assigns nearest eligible responders, normally no more than two per threat, leaves other members patrolling and maintains the boundary even when the customer leaves. No follow-group membership. Return from boundary violations first. Injured members choose a reachable fallback post inside the zone, not an uncontrolled flee task; other members take over their assignments. Responder assignments are sticky until target invalidation, new higher-priority evidence or a boundary/health transition. A changed target clears the incompatible old task once. Rebuild posts only on explicit zone relocation and reset related memory. Do not initiate replacement at the customer's new position when the zone is elsewhere.

## Required native plugin

Build vice_services.asi as a Windows x64 C++20 VISE plugin using the public v0.5.0 SDK, no standalone injection. Install to <runner>/plugins/ beside other VISE plugins. Public ABI exports vise_plugin_init and vise_plugin_shutdown. Use host event bus (ABI 1.3+, current SDK 1.5); never call game natives from DllMain, init, overlay, shutdown or a foreign thread. Check capabilities and native call status, validate player/NPC/type/model, limit queue and use bounded requests. No direct writes into engine memory. New orders require a confirmed ASI handshake. There is no production profile fallback when the plugin is absent. Existing active orders can end or continue safely. A missing reply after a mutation request is uncertain; never reapply a multiplier blindly.

Protocol v1, named events vcser:hello, vcser:hello_reply, vcser:profile, vcser:profile_reply. Requests and replies are strict ASCII strings carried as JSON strings (public vise.events.emit supports string payloads). Session nonce and request ID match replies; no arbitrary native-name dispatch. Profile payload carries version, session, request id, 32 hex characters for the 16-byte actor handle, 16 hex characters for model key, baseline max/current health, package id. Read-back response carries version, session, request id, status, actual max/current health and armor readiness. Exact status: ok, refused, unsupported, uncertain. Cache bounded completed IDs within the current session, reject malformed or duplicate request bodies. At most 8 queued operations. Use a short handshake timeout (1 s) and mutation request timeout (2 s). The native plugin must not receive or spend money; all charges stay in Luau. Unsubscribe and drop queued requests on shutdown; ignore stale session replies on script reload.

Native operations for this release are one-time health/armor setup and read-back/diagnostics via documented native cells. Use PED::GET_PED_MAX_HEALTH (h->i32, 0x17CDB10CB8FF5BE9), PED::SET_PED_MAX_HEALTH (h,i32->, 0xB0CBE62C0A09C873), ENTITY::SET_ENTITY_HEALTH (h,i32,h,b,b->, 0x742054EA53D89812) and checked per-zone armor operations already used by the Luau module. Prefer native status checks over wrapper defaults. No speculative custom rifle grant, no arbitrary entity spawn return via unverified internal APIs. A future verified item-grant or spawn-result bridge can be added behind a capability without changing the order or AI interfaces.

## Build, test and delivery

Build on Windows with CMake >=3.24, MSVC 2022 and the pinned VISE-Developer-SDK-0.5.0-windows-x64.zip. Official asset SHA256 95d85cff7238addf0ac769c151cc9f6fc186ff453542db16822732edde4f8efa. Build ASI source and mock tests, execute the SDK offline host, publish CI artifact only after successful tests. Keep offline Luau tests and add contract, intent, replacement, gear, malformed-event, no-plugin and timeout tests. Package scripts plus required plugin; install.cmd takes a runner root, preserves stock VISE libraries, supports dry-run, never overwrites unrelated files. No binary claims until a build artifact is verified. Windows/LARP live acceptance is separate from simulated tests.

Acceptance: order each duration/package; verify exact bank debit once and no debit before readiness; kill a guard early and verify one free replacement with time paused; lose a Backup member and verify same-zone replacement while survivors patrol; test second loss, expiry, cancellation, full vehicle, moving vehicle, indoor/outdoor transitions, no-plugin mode, plugin reload, native failure, insufficient balance, stale/ambiguous spawn handles and UI navigation. Verify no unrelated NPC modification and no new native trampoline faults. Use logs with stage/order/session identifiers but no memory dumps. Tests cannot establish live AI routing, weapon availability, armor behavior or crash freedom until tested in the runner.

## Sources and constraints

- Public SDK and event ABI: https://github.com/letilav0/VISE/blob/v0.5.0/sdk/include/vise.h
- SDK build and offline host: https://github.com/letilav0/VISE/blob/v0.5.0/docs/sdk-quickstart.md
- Native verification: https://github.com/letilav0/VISE/blob/v0.5.0/docs/natives-verified-1.0.2.1.md
- Existing asynchronous creation limitations: https://github.com/letilav0/VISE/blob/v0.5.0/core/include/vise/ped_spawn.hpp and https://github.com/letilav0/VISE/blob/v0.5.0/core/include/vise/vehicle_create.hpp
- Use only project-owned or appropriately licensed code. Retain the current scripts/icons/vice_services.png and native display integration. No unrelated game-title references in project files or commit messages.
