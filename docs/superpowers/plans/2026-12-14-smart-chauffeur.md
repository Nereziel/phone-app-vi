# Smart Chauffeur and Adaptive Vehicle Routing Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace fixed cruise targets with native vehicle-dependent requests and improve chauffeur destination and passenger-state handling.

**Architecture:** Add one Luau vehicle policy module and reuse existing Road and Runtime helpers. Keep role state machines, engine route tasks and contract manager authoritative.

**Tech Stack:** Luau, VISE v0.5.0 native API, Node luau-web, existing Windows ASI.

**Spec:** docs/superpowers/specs/2026-12-14-smart-chauffeur-design.md

## Global Constraints
- Existing branch vice-services-1.0; main unchanged.
- VISE v0.5.0, matching protocol v2, version 1.0.6, no added dependencies.
- No direct physics/handling mutations or global traffic changes; no teleport, new phone controls or price changes.
- Estimated speed m/s: finite positive, <=134.112; fallback to existing role targets. Chauffeur near target caps 18/9 m/s at 55/28 m; response roles use 9 m/s at 28 m only, with 8 m exit hysteresis.
- Exterior destination <=30 m horizontal/3D bound and <=4 m height. Roadside is best effort, not guaranteed parking.

## Review Focus
- Invalid speed native: nil, false, NaN, infinity, zero or unsupported; use role fallback.
- Slow vehicle: never accelerate when entering an approach band.
- Distant/unavailable or indoor road node: bounded lookup, refuse invalid points; never drive directly through buildings.
- Passenger leaves, waypoint removed while waiting: brake, do not resume obsolete route.
- Moving detour, unchanged waypoint and dense traffic: no repeated task dispatch; retain bounded watchdog retry and safe cleanup.

### Task 1: Shared driving policy
Files: create scripts/lib/vcser_driving.luau; modify bodyguard, team_transport, medical and chauffeur modules; tests/contracts.mjs and tests/services.mjs.
Interfaces: Driving.maximum(vehicle, fallback) -> number; Driving.flags(style) -> number; Driving.approach(distance, previousBand, response) -> 0|1|2; Driving.target(maximum, band) -> number. Native GET_VEHICLE_ESTIMATED_MAX_SPEED h->f32. Flags use StopForCars, StopForPeds, StopAtLights, and documented ChangeLanes/UseShortCutLinks; use no oncoming/offroad flags.
- [ ] Add failing tests for speed 48 m/s, invalid/NaN/zero fallback, slow 5 m/s, flags, and hysteresis thresholds; verify red.
- [ ] Integrate vehicle-specific requests into existing task dispatch paths and update integration mocks for actual returned speed and deceleration; preserve watchdogs and independent vehicle snapshots.
- [ ] Run node tests/contracts.mjs and node tests/services.mjs; verify success; commit.

### Task 2: Chauffeur destination and passenger lifecycle
Files: scripts/lib/vcser_chauffeur.luau, scripts/lib/vcser_road.luau, tests/services.mjs.
Interfaces: Road.destination(point) -> validated exterior point or nil; Road.side_of_road(node, destination) -> candidate or nil; keep Driver.command(c,action), Driver.tick(c,dt). Use documented roadside signature v3,f32,buf,buf->b with radians input/degrees output, aligned buffers. Validate distance, elevation, exterior; fall back to node. Cache by requested destination; defer distant unstreamed waypoint resolution and stop if invalid near destination. Preserve explicit stop and cancellation.
- [ ] Add failing mocked tests: indoor waypoint resolves to exterior road, invalid curb falls back, destination move changes route once, stationary unchanged waypoint does not resend, exit brakes then reboard resumes, missing waypoint while paused clears route, guard wait and pickup preserved.
- [ ] Implement road resolver, cached route goal and pause/resume state with staged speeds. Avoid issuing drive while braking or required passengers missing.
- [ ] Run both Luau suites and commit.

### Task 3: Verification and release notes
Files: README.md, docs/testing/live-protection-checklist.md, docs/testing/implementation-notes.md, scripts/vice_services.luau, native/src/plugin.cpp.
- [ ] Document estimated speed vs actual, fallback, driver flags, curb limitations, resume, no new controls, and live acceptance cases.
- [ ] Set version 1.0.6 (protocol remains v2).
- [ ] Verify offline tests and Windows workflow on exact commit; report live verification outstanding. Keep main unchanged.

## Execution ledger
- Ruling: remote-only environment (local git DNS unavailable), use isolated smart-chauffeur-1.0.6 branch and GitHub Actions for red/green. No local worktree or independent subagent available.
- Ruling: response vehicles start near 50–55 m, so omit the first 55 m approach band for response roles. Otherwise the new vehicle-dependent request would rarely take effect; actual braking remains native and live acceptance is required.
- RED: test-only commit 6b09b68008e99ec27921d3d6d21851dfeff06e29, workflow 49292009621, failed existing Backup integration at four members drive together because the native task still used old fixed speed. Correct mock flag position to match the skipped model cell.

- GREEN (initial): commit 227383a9234e3d209fbfb669115abcc8acd512ce, offline 49292529564 and Windows 49292529357 succeeded.
- Final self-review (no independent reviewer): route intent could be cleared before the existing native task stopped, and a rejected task-clear was ignored. RED 32610244824c475451a312f280af9d32b690419d, offline run 49292813413 failed the expected stale-task assertion. Roadside tests passed. Track the native task separately; retry braking/clear and do not resume until clear returns success. Final integration tests include direct guard cruise and ambulance cruise assertions.
