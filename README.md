# Vice Services

A VISE Luau phone app for on-demand paid NPC services. Version 0.2 adds a bodyguard dispatcher and a reactive companion state machine.

## Installation

Copy this repository's `scripts/` tree into the VISE runner's `scripts/` directory, preserving the `lib/` subdirectory. Do not remove the upstream VISE libraries. The app requires the current VISE phone UI, native bridge, `phone_app`, `npc_director` and its dependencies.

In `vise.ini`:

```ini
[vise]
enable_overlay = true
enable_luau_watch = true
```

Open the in-game phone and select Vice Services. Use the phone toolkit's keyboard or controller navigation. Select Bodyguard, choose an arrival mode and confirm. The default price is $500 for ten minutes of active service. The wallet is debited only after arrival; orders that fail before arrival are not charged.

## Arrival modes

| Mode | Auto selection weight | Model pool |
| --- | ---: | --- |
| Car | 60% | Impaler, Stanier G2, Asterope GZ, Intruder |
| Motorcycle | 30% | Sanchez, Esskey, Carbon RS, Lectro |
| Scooter | 10% | Boomazoom mobility scooter |
| On foot | Fallback or manual | Private security bodyguard |

Auto selects the category and a random starting model from its pool. Manual selection fixes the category but still varies the model. Vehicle models are checked through VISE. A road node is chosen away from the customer; if no usable vehicle/road is found, the dispatcher attempts a pedestrian arrival. Arrival can be cancelled before payment. The app displays the selected model and current AI state.

## Behavior

- Dispatch, approach, park, exit, walk to customer, follow, catch up, protect, retreat, wait and passenger states.
- Periodic local threat detection prioritizes confirmed attackers, not arbitrary nearby NPCs.
- Attempts to board a stationary customer vehicle when a passenger seat is free.
- Follow me / Wait here controls, dismissal, service expiration and cleanup.
- Low-health retreat from confirmed threats.
- No invincibility, forced player vehicle entry, or global hostility changes.

The service interface is independent of the phone UI. Configuration for price, duration, bodyguard model and loadout is in `scripts/vice_services.luau`. Arrival model pools and AI logic are in `scripts/lib/bodyguard_ai.luau`.

## Compatibility and limitations

Targeted at the VISE 1.0.2.1 native ABI and current phone toolkit. The implementation uses documented model keys, script-tick native calls and aligned buffers. The full in-game behavior has not been tested. Routing, two-wheel driving, boarding and task semantics need runtime verification. The scooter is a mobility scooter, not a confirmed stand-up kick scooter. Threat detection is a bounded closest-ped scan, not a complete entity enumeration. Vehicle creation is asynchronous and returns no entity handle, so the dispatcher uses a model/position match after a precheck; ownership and late spawn cleanup cannot be guaranteed. Unused vehicles are released rather than deleted. The phone content is an overlay.

Upstream documentation: https://github.com/letilav0/VISE
