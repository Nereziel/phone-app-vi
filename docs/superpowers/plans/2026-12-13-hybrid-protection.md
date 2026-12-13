# Hybrid Protection Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Deliver affordable, resilient personal and area protection contracts with a shared AI runtime and an optional native VISE plugin.

**Architecture:** Keep the existing Luau phone and service adapters. Move contract ownership and task arbitration into independently tested modules. The optional C++20 plugin uses the public host event bus for bounded, one-time actor profile operations with an explicit handshake and read-back.

**Tech Stack:** Luau, Node 22 + luau-web 1.5.1, VISE v0.5.0 SDK, C++20, CMake 3.24+, MSVC 2022, GitHub Actions.

**Spec:** [Hybrid protection design](../specs/2026-12-13-hybrid-protection-design.md)

## Global Constraints

- Preserve the existing native phone display, automatic arrival, Chauffeur and Medical.
- All new Luau library files use the vcser_ prefix. Bank only. No extra debit for a replacement. No guessed task tokens, hard-coded engine function addresses, custom hooks or arbitrary game memory writes.
- Price per 10 active minutes: Standard $200, Professional $300, Tactical $400, Backup $800. 10/20/30 minute terms. Professional defaults to 10 minutes; Backup defaults to 60 m.
- One confirmed-death replacement allowance per protection contract. Pause countdown during replacement. Queue wait <=30 s; dispatch <=120 s Bodyguard, <=85 s Backup. Missing/unstreamed actor is not confirmed dead.
- Use the verified v0.5.0 SDK and asset digest in the spec. No claim of live compatibility from mock tests. Current working main is preserved until the implementation branch passes its gates.

## Review Focus

- A duplicate or late profile acknowledgement must not apply a second health multiplier or debit.
- An absent plugin, unsupported ABI, malformed message or fault must not prevent ordinary bank-only service from running or mutate unknown actors.
- A lost/unstreamed actor, owner switch or reload must not automatically create a duplicate or charge a second order.
- Cancellation during an accepted spawn, queue timeout or expiry during replacement must not leave the manager permanently locked.
- Premium equipment unavailable, bank change after quote, zone moved and full/moving vehicles must not silently change the service sold.

## Task 1 — Price catalog and minimal checkout

**Files:** Modify scripts/lib/vcser_order.luau, scripts/vice_services.luau, README.md, tests/services.mjs; Create tests/contracts.mjs.

**Interfaces:** `Order.quote(service, termIndex, packageIndex, optionIndex) -> quote?, reason?`; quote includes price, duration, packageId, gear and transport. gear retains armor/rifle flags for current AI adapters. Add `Order.available_packages(capabilities)` for the availability UI. Bodyguard option transport is always Auto. Backup transport continues to carry the radius. Preserve oneShot and Chauffeur quote semantics.

- [ ] Write failing tests against the new catalog: `assert(quote(bodyguard,1,1).price==200)`, `assert(quote(bodyguard,3,2).price==900)`, `assert(quote(bodyguard,2,3).price==800)`, `assert(quote(backup,3,1,3).price==2400)`; invalid duration/index and unavailable Tactical reject. Assert new checkout defaults, quote immutability and no arrival row. Preserve medical $250 and chauffeur $350/20 min tests.
- [ ] Run `node tests/services.mjs && node tests/contracts.mjs`; expect the new assertions to fail against 0.9.
- [ ] Implement package rates/availability and minimal checkout. Display unavailable Tactical rather than selling unverified rifle delivery. Copy quote into order. No bank writes in UI or quote module.
- [ ] Run all Luau tests and inspect price labels. Commit only changed catalog/UI/tests/docs.

## Task 2 — Shared contracts, lease and replacement lifecycle

**Files:** Create scripts/lib/vcser_service_manager.luau, tests/contracts.mjs (extend); Modify scripts/vice_services.luau, scripts/lib/vcser_bodyguard_ai.luau, scripts/lib/vcser_backup_ai.luau, tests/services.mjs.

**Interfaces:** `Manager.new(deps, services) -> manager`, deps supplies player, balance/can_charge/charge, log, markers, now/tick; `manager:request(id,quote)`, `manager:tick(dt)`, `manager:command(id,command,arg)`, `manager:order(id)`, `manager:shutdown()`. Service adapter exposes begin(ctx), dispatch(ctx,dt)->ready?,reason?, tick(ctx,dt)->status?,reason?, cancel(ctx), stop(ctx), optional replace(ctx,loss,dt) with a bounded completion result. Use structured terminal/loss results; distinguish confirmed death from missing. Preserve existing adapter compatibility for Chauffeur/Medical. Order contains immutable price/duration/gear, paidAmount, remaining, owner, phase, allowance, lease and queued commands.

- [ ] Write failing mock lifecycle assertions: initial dispatch not charged; readiness debits exact quoted price once; `confirmed_loss` starts exactly one replacement; `remaining` unchanged during queued/replacing frames; replacement completion retains same paidAmount and no debit; second loss ends or Backup continues reduced. Missing handle never starts replacement; owner change/shutdown cancels; cancellation and timeout release lease after bounded drain. Assert living Backup members continue ticking and original center/post survive replacement. Assert two active orders coexist but only one spawn lease holder.
- [ ] Run new lifecycle suite and observe failures on missing manager/old immediate termination.
- [ ] Extract the main order lifecycle into the manager. Add initial dispatch and replacement scheduling, immutable payment state and safe ending. Preserve previous held post on replacement, don't rejoin group until appropriate. Explicitly record confirmed death only when alive/existence queries support it. Update phone to render manager state and expose cancel/dismiss and replacement remaining.
- [ ] Implement role adapters for replacement: fresh Bodyguard cast with retained contract; Backup spawns one replacement at the missing member's stored post using existing cast/validated positions, does not recreate surviving team. No player-follow behavior for Backup. Reject unreachable remote zone after bounded timeout.
- [ ] Run contract and existing integration tests; inspect debit counts and lease transitions. Commit.

## Task 3 — Validated actor setup and native bridge

**Files:** Create scripts/lib/vcser_actor.luau, scripts/lib/vcser_native_bridge.luau, tests/actors.mjs; Modify scripts/lib/vcser_equipment.luau, scripts/lib/vcser_bodyguard_ai.luau, scripts/lib/vcser_backup_ai.luau.

**Interfaces:** `Actor.observe(handle)->snapshot?,reason?` with exists/dead/player/model/position/maxHealth/health/vehicle fields, unknown distinct from false. `Actor.prepare(ctx,actor,profile,dt)->ready?,reason?` uses profile rates and current checked weapon/armor. `Bridge.new(events,clock)`, `bridge:hello()`, `bridge:prepare(request)`, `bridge:poll(id)`, `bridge:close()`. Request/reply fields and event names as in spec. Fallback only after no capability or explicit pre-mutation refusal; mutation timeout is uncertain.

- [ ] Add failing tests: for base max 200, profile target max =240/300/350/270 (Standard/Professional/Tactical/Backup); for base 390, cap 400; base >400 not reduced; initial health fraction preserved; profile once per actor; zero/invalid capacity cannot fulfill guaranteed armor; owned pistol not a rifle. Test missing plugin, refusal before writes, malformed response, stale session, duplicate reply, unknown health and timeout after accepted request.
- [ ] Run actor suite and verify failure.
- [ ] Implement checked observation, profile calculation, native bridge handshake and local verified Luau fallback. Use PED::GET_PED_MAX_HEALTH rather than conflicting legacy getter signature; read-back actual maximum and health, never heal after activation. Read-back weapon and armor readiness before marking premium ready. Keep actor handle validation and task/native guard separate from gameplay policy.
- [ ] Integrate actor readiness with both services and replacement path. No new direct engine pointers or item-task tokens. Run tests; commit.

## Task 4 — Shared intent scheduler and role policies

**Files:** Create scripts/lib/vcser_ai_runtime.luau, tests/ai_runtime.mjs; Modify vcser_protection.luau, vcser_bodyguard_ai.luau, vcser_backup_ai.luau in scripts/lib and tests/services.mjs.

**Interfaces:** `Runtime.new(actor)`, `runtime:update(observation,dt)`, `runtime:request(intent,issue,clear)`, `runtime:reset()`. Intent includes kind, target or goal, stable revision, refreshInterval, priority. `Protection.poll/scan/pick` remain shared evidence interfaces and receive cached observations. Service roles choose an intent; arbiter alone issues/refreshes it.

- [ ] Add failing tests: identical intent across 10 x .15 s ticks does not repeatedly clear/reissue; target change clears once; invalid target and stale evidence cannot continue combat; low-health state enters at <=.40 and leaves >=.55; regroup >35 until <=18; Hold post remains fixed despite customer movement. Four-member Backup assigns <=2 to a single enemy, others patrol, injured member returns to reachable in-zone post, changed zone clears assignments, player leaving zone does not relocate it. Full/moving vehicle and different interior do not force seat or teleport. Wanted-only neutral NPC does not trigger default attack.
- [ ] Run role/runtime tests and confirm red.
- [ ] Implement single task arbiter, shared bounded observations and policy priorities per spec. Keep native task calls from known adapters; no speculative explicit cover native. Make alliance/link changes follow intent transitions and restore only owned links. Keep existing arrival model pools and fallback.
- [ ] Run full offline suite. Commit.

## Task 5 — Native ASI implementation and Windows verification

**Files:** Create native/CMakeLists.txt, native/src/plugin.cpp, native/src/protocol.hpp, native/src/profile.hpp, native/tests/profile_tests.cpp, .github/workflows/native-build.yml; Modify README.md.

**Interfaces:** exported VISE_PLUGIN_ENTRY/VISE_PLUGIN_SHUTDOWN; event protocol v1 as specified. C++ helpers parse strict string JSON payload and return typed request or invalid; profile helper takes a checked native invoker and immutable request, returns explicit status and observed stats. Use the public VISE API only. No money/native-name dispatch or unrelated hooks.

- [ ] Add C++ mock tests for malformed/oversize input, bad handle/model/player/dead NPC, duplicate request ID, profile factors, exact native cells including 7-cell health setter, failed read-back, no-op/rejected setter, unsupported native capability and shutdown. Test request queue limit 8 and stale session handling. Add bridge contract fixtures consumed by Luau tests. Run `cmake -S native -B build/native -A x64 -DCMAKE_PREFIX_PATH=<sdk>`, `cmake --build build/native --config Release`, `ctest --test-dir build/native -C Release --output-on-failure`; expect missing implementation/failing tests.
- [ ] Implement SDK ABI handshake, event subscription, checked bounded profile service and responses on script tick. Use pinned SDK v0.5.0. Resolve verified native calls by known hashes/names with status checks. Reject player, mismatching model, dead or invalid handle, changed baseline, unsupported profile. Use absolute target values and dedupe completed request IDs. Refusal after any possible mutation is uncertain, not a retry instruction. Unsubscribe on shutdown without native calls.
- [ ] Windows CI downloads official SDK, verifies SHA256 from spec, discovers VISEConfig.cmake and vise-sdk-host.exe in extracted kit, builds Release .asi, runs CTest and offline SDK host. Verify exports and upload binary only on success. Run offline host even with no game natives; it must load, tick and shut down safely. Confirm CI success before publishing artifact. Commit.

## Task 6 — Integration, packaging and acceptance

**Files:** Modify install.cmd, README.md, .github/workflows/offline-tests.yml; Create docs/testing/live-protection-checklist.md.

- [ ] Add automated package/checkout tests for real quote and manager wiring, cancellation while replacing, no plugin, plugin handshake failure, one debit, no extra debit, insufficient funds changed during dispatch, concurrent orders, old scripts with missing optional ASI, and native plugin failure reporting. Assert installer dry-run and that only owned files are targeted. Test syntax compilation of all project Luau files.
- [ ] Run full suite; fix failures before integration.
- [ ] Package scripts and optional verified ASI with install instructions and SDK build instructions. Installer uses supplied runner root or explicit prompt rather than fixed machine path; dry-run leaves files unchanged. Never overwrite upstream libraries. Ensure native build artifact is present before claiming binary delivery; if CI unavailable, distribute source/build instructions and label binary unbuilt.
- [ ] Complete live checklist for LARP or mark each unexecuted item as not verified. Keep live engine behavior distinct from tests. Review changes, inspect branch diff, confirm no unrelated changes and run all checks. Merge only with successful offline checks and documented remaining live limitations.

## Execution

Use isolated branch/worktree to keep 0.9 main usable. Sequential tasks share contracts/actor interfaces; inline execution is the practical default in the current GitHub connector environment. The current environment has no independent subagent dispatch or live runner. Windows CI provides native compilation and offline tests, not in-game verification.
