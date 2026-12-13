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
