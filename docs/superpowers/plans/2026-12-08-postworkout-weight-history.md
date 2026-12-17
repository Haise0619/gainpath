# Post-workout check-in and weight history

Owner-approved scope: canonical Studio main, optional weight/effort/note after durable completed training save. Reuse existing connected check-in and immutable bodyMeasurements API; no backend/schema/rules changes needed. Every successful new request creates a measurement; retries stay idempotent. No workout counting/reward/booking changes.

- [x] Wire real individual and routine result entrypoints after durable save only, suppress per-exercise duplicate prompts in routines and history.
- [x] Preserve existing sourceWorkoutId in the client measurement DTO, derive immutable sorted report/deltas with all same-day records retained.
- [x] Show latest/previous and loaded-period changes, full measurement time, post-workout labels, existing pagination/retry/account guards. Never infer fat loss or causal workout effect from a measurement.
- [x] Verify save/skip/retry/failed-save/repeated view/account change and long-term record calculations; build and scoped review. Physical training acceptance remains separate.

Before files/evidence: build/postworkout-weight-20261208. Main project is C:/Users/Ngzhe/StudioProjects/gainpath. Backup reference only.

