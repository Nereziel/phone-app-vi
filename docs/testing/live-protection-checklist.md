# Vice Services 1.0 live acceptance

All items below require the actual installed runner. Offline tests and Windows compilation do not count as live passes.

- [ ] Install the matching Windows artifact into a clean VISE 0.5.0 runner; check ASI initialization in vise.log.
- [ ] Missing ASI prevents new orders; restart with matching plugin restores availability.
- [ ] Open and close phone repeatedly; no stock-menu double navigation.
- [ ] Order Standard and Professional at 10/20/30 minutes, confirm actual weapon, max health, armor and exactly one bank debit.
- [ ] Check Tactical remains unavailable with no verified collection. Unsupported premium armor or rifle fails without charge.
- [ ] Outdoor car/motorcycle/mobility scooter and indoor pedestrian arrival; check route, seating and no native trampoline fault.
- [ ] Bodyguard follows, waits at fixed post, regroups, boards an available passenger seat, refuses full/moving vehicle, returns after combat.
- [ ] Injury threshold and recovery; verify native AI actually survives reasonably without invulnerability.
- [ ] Confirm death of a paid bodyguard; one replacement, same quote, time paused, no new debit; second death ends.
- [ ] Order Backup; four separate sectors, maximum two responders per threat, zone remains fixed when player leaves.
- [ ] Confirm loss of one member; surviving members patrol while replacement fills the original sector; no duplicate or charge.
- [ ] Move zone, cancel during arrival/replacement, dismiss, expire, player change, script reload, unstreamed actor.
- [ ] Verify insufficient bank balance, ASI timeout, invalid model, inaccessible navmesh and ambiguous vehicle snapshots fail safely.
- [ ] Verify Chauffeur/Medical and stock libraries remain functional.
- [ ] Review vise.log for native faults, repeated debits, orphaned NPCs and stale task/marker cleanup.

Known limitations: no stable general-purpose item grant or transaction-history API; asynchronous spawn ownership remains inferred; health/armor support varies by model and runner. No live runner is available in this implementation environment.
