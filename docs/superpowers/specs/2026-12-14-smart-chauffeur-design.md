# Smart Chauffeur and adaptive vehicle routing

## Intent
Remove arbitrary cruise-speed caps for all service vehicles; let native driving use the actual vehicle's capability and traffic/path constraints. Improve the chauffeur's destination selection, arrival and passenger handling without new phone actions.

## Approaches
1. Keep fixed speed tables: easy, but unnecessarily limits different vehicles.
2. Native route tasks plus a small shared policy: selected. Read the vehicle's estimated maximum speed; choose documented driving flags; request staged deceleration only near the destination. Preserve the existing task, ownership and cleanup boundaries.
3. Direct throttle/physics overrides or bespoke route following: rejected as intrusive, costly and brittle.

## Design
- All outbound services (Bodyguard, Backup, Medical, Chauffeur) use the vehicle-specific estimated maximum speed (m/s) from the pinned SDK native. Accept finite positive values up to the documented 134.112 m/s return ceiling; when unavailable use the existing role-specific conservative fallback. No global limit, boost, handling or power mutation.
- Driver styles use different documented lane-change/shortcut flags, never deliberate oncoming/off-road driving; all stop for cars, pedestrians and traffic signals. Preserve existing labels/prices. Relaxed omits lane-change and shortcut flags, Normal allows lane changes, Express also allows shortcuts. Service response uses Express flags. The speed request is not a guarantee of actual speed or driver compliance.
- Stage arrival speed from estimated capability: chauffeur slows to at most 18 m/s inside 55 m and at most 9 m/s inside 28 m; short response dispatches use the final 28 m band only (otherwise the 50–55 m staging leg would already be capped). Use 8 m hysteresis when moving away. Never increase a slow vehicle's target. Keep the existing stopped-exit and stall protections.
- Chauffeur resolves waypoint/pickup to an exterior road node (within 30 m and 4 m elevation); prefer a validated roadside native result near the destination when possible, else use the road node. Roadside is a candidate, not a guarantee of parking legality, occupancy or exact route completion. Re-evaluate only on route change, meaningful goal movement, limited retry, or when initially unavailable. Do not query arbitrary far unstreamed roads every frame.
- Preserve requested waypoint on a passenger exit; brake and wait until customer and following bodyguard are aboard, then resume if the waypoint is still valid. Explicit Stop, removed waypoint, dismissal, expiry and blocked route clear route intent. Pickup still requires an on-foot outdoor customer. Never resume after cancellation, death or owner change.
- Keep the existing 500 ms chauffeur observation cadence, vehicle identity, existing price, ownership inference and bank semantics. Use documented Luau ABI only; retain matching v2 ASI and version label 1.0.6. No extra phone controls, global traffic changes, teleport or additional dependencies.
- Scope: outbound trips only; the ambulance's post-treatment departure may keep its existing low speed, because it is a departure rather than an urgent trip. Live handling, streaming, curb selection, actual speed and native task cancellation require runner verification.
