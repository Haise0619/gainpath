# Post-workout weight history — 8 December 2026

Canonical project: C:/Users/Ngzhe/StudioProjects/gainpath.

Completed individual workouts offer optional weight, effort and note after durable save. Completed routines offer it once at the persisted final summary. History, intermediate routine exercises, fixtures and failed saves do not offer new check-ins. Skipping remains supported.

Every new valid weight is an immutable measurement through the existing API, retaining its workout identifier. Retries are idempotent. Existing profile weight is not overwritten. Validation remains 35–160 kg with one decimal. No backend source, schema, Functions or Rules changed.

Open Member Progress > Goals & wellbeing > Body metrics (page title Weight & BMI), or Profile > Body metrics. History retains multiple same-day measurements, Malaysia timestamps, source labels, previous-record change and loaded-period change. Load older measurements for longer history. Changes do not infer fat lost during training.

Initial verification: 36 focused Mobile and 22 measurement backend tests passed, plus 34 existing chat tests. Android arm64 debug build succeeded with the existing signing certificate. Initial APK installed and launched with identity and all 103 inventoried stored files preserved. Evidence: build/postworkout-weight-20261208/phone. No real workout or weight was fabricated. Physical training acceptance remains user-driven. A broader existing history-loading UI test has a prior pumpAndSettle timeout; scoped save/check-in tests pass.

## Entry-point correction

User acceptance identified that Profile Body metrics still rendered profile-only weight. Its route now opens the connected history report, matching Progress. Goal comparison now prefers the latest dated measurement and shows its source. Empty history falls back to labeled profile data; failed measurement loading displays unavailable instead of stale current weight. Profile basic-stat/edit fields remain independent original profile data.

17 focused Goal, Profile navigation and weight report tests pass, including latest-record, empty-history and failure cases. Corrected APK build succeeded. Phone was disconnected during the correction, so corrected APK installation and physical acceptance remain pending. No backend deployment or migration is required.
