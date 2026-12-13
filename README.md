# Vice Services

![Vice Services app icon](scripts/icons/vice_services.png)

A VISE Luau phone app for on-demand paid NPC services. Version 0.4 adds a fixed-zone backup team, parallel service management, and a custom phone icon.

## Installation

Copy this repository's `scripts/` tree into the VISE runner's `scripts/` directory, preserving the `lib/` and `icons/` subdirectories. Do not remove the upstream VISE libraries. The app requires the current VISE phone UI, native bridge, `phone_app`, `npc_director` and its dependencies.

In `vise.ini`:

```ini
[vise]
enable_overlay = true
enable_luau_watch = true
```

Open the in-game phone and select Vice Services. Use the phone toolkit's keyboard or controller navigation. Select Bodyguard, choose an arrival mode and confirm. The default price is $500 for ten minutes of active service. The in-game bank account is debited only after arrival; orders that fail before arrival are not charged.

## Arrival modes

| Mode | Auto selection weight | Model pool |
| --- | ---: | --- |
| Car | 60% | Impaler, Stanier G2, Asterope GZ, Intruder |
| Motorcycle | 30% | Sanchez, Esskey, Carbon RS, Lectro |
| Scooter | 10% | Boomazoom mobility scooter |
| On foot | Fallback or manual | Private security bodyguard |

Auto selects the category and a random starting model from its pool. Manual selection fixes the category but still varies the model. Vehicle models are checked through VISE. A road node is chosen away from the customer; if no usable vehicle/road is found, the dispatcher attempts a pedestrian arrival. Arrival can be cancelled before payment. The app displays the selected model and current AI state.

## Bodyguard appearance and gear

Each order randomly starts from a curated roster of eight private-security and security-guard models, including three female variants. Before dispatch, VISE checks that the model is a valid ped in the running build. Set `CONFIG.model` to a specific model name or 64-bit key to disable random appearance. Clothing comes from the chosen model; individual clothing presets are not forced.

- Suitable existing pistols or SMGs are retained when ownership is confirmed. Otherwise the app requests the documented `lo_police_officer` collection. That collection has been observed to yield the Klose K17. The phone reports the best weapon read back from the ped, not a guessed grant.
- A 60% chance of one-time armour supplementation uses 35–75% of each supported zone's reported capacity, never reducing existing armour. No armour is added if the model reports no usable capacity. Armour is not replenished in combat.
- Individual weapon grants are not randomized yet: the supplied weapon keys identify items, not the asynchronous grant protocol or weapon collections. Different native model equipment may produce different weapons.
- Appearance, weapon and current armour value are shown on the order page. Unknown equipment is reported as unconfirmed.

## Backup - area security

Select **Backup** in the phone app, choose a patrol radius (40, 60 or 90 m), and confirm. Default cost: $2,500 for 10 minutes. A team of four NPCs from the curated security roster is deployed at separated pedestrian positions in a fixed zone centred on the customer's location when the order is submitted. The app attempts to mark the radius on the map. This version deploys the team on foot; it does not dispatch a shared vehicle.

- The team patrols its assigned posts and engages confirmed attackers of the customer (while inside the zone) or team members, rather than neutral NPCs.
- If a guard or target leaves the boundary, the AI clears its combat task and issues a return-to-zone task. The engine can still temporarily carry NPCs across the boundary.
- The zone does not track the player. **Move zone here** explicitly relocates the centre to a nearby player position (within twice the current radius), if suitable posts exist.
- **Withdraw team** ends the service. No automatic replacement of lost members or automatic refunds after activation.
- The team is charged only when all four members are present in the zone and their equipment is confirmed (when armed is enabled). Cancelled or failed deployments are not charged.
- The bodyguard and one backup team can run simultaneously. Open either active service from the home menu to manage it independently.

Controls: arrow keys or D-pad to select; left/right to change arrival or radius; Enter/A to confirm; Backspace/B to return. The app keeps orders running when the phone is closed.

## Behavior

- Dispatch, approach, park, exit, walk to customer, follow, catch up, protect, retreat, wait and passenger states.
- Periodic local threat detection prioritizes confirmed attackers, not arbitrary nearby NPCs.
- Attempts to board a stationary customer vehicle when a passenger seat is free.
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

## Compatibility and limitations

Targeted at the VISE 1.0.2.1 native ABI and current phone toolkit. The implementation uses documented model keys, script-tick native calls and aligned buffers. The full in-game behavior has not been tested. Routing, two-wheel driving, boarding, model appearance, gear acquisition and armour semantics need runtime verification. The scooter is a mobility scooter, not a confirmed stand-up kick scooter. Threat detection is a bounded closest-ped scan, not a complete entity enumeration. Vehicle creation is asynchronous and returns no entity handle, so the dispatcher uses a model/position match after a precheck; ownership and late spawn cleanup cannot be guaranteed. Unused vehicles are released rather than deleted. Backup uses bounded closest-ped sampling, asynchronous local NPC creation, and coordinate tasks; patrol routing, radius blips, weapon readiness and engine behavior at the boundary still require in-game testing. Late asynchronous spawns cannot always be reclaimed by the upstream director. The phone content is an overlay; the custom PNG is used for the native app tile.

Upstream documentation: https://github.com/letilav0/VISE
