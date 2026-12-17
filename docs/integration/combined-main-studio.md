# Combined features in the canonical Android Studio project

Verified 6 December 2026. Main: C:/Users/Ngzhe/StudioProjects/gainpath. The membership-upgrade-work directory is backup/reference only. All implementation changes in this integration target main; the backup was read, not overwritten.

## Delivered in main

- Exercise Insights uses the responsive exercise-guidance coverage list, retaining counts, status, filters and catalog actions. Main renders at 360px with 200% text and 1100px were inspected.
- Shared charts expose full category, series, units and unavailable values through hover/tap and supported keyboard controls. The inventory finds tooltips on all 44 Syncfusion charts. Revenue inspection retains cents; the MYR123.45 regression failed before correction and passes afterward.
- Admin report headers and section actions open a structured print preview with Print / Save PDF. Member Workout report exports the selected scope through the native structured renderer. Coach Earnings exports a structured statement. CSV, unavailable-value semantics, account guards and save/cancel behavior remain.
- Existing coach-calendar filtering, unread-message hooks, Coach layout, group-class workflows and chat attachments are retained.
- Main now contains the already-deployed measurement API and scoped calendar/chat backend sources, dependencies, tests and additive Rules/index definitions. Coach queries retain their existing field filtering and stricter role guard. No Firebase deployment or product-data mutation was performed in this integration.

## Fresh verification

| Check | Result |
| --- | --- |
| Main Admin coverage, graph, PDF and calendar tests | 27 passed; 1 optional capture test skipped |
| Main Mobile PDF, report, measurement and Coach tests | 33 passed |
| Shared chart interactions | 6 passed |
| Chat attachment preservation | 7 passed |
| Measurements, chat and calendar backend | 50 passed |
| Existing main Coach access/calendar regressions | 23 passed; 1 emulator-only test skipped |
| Isolated private-chat Rules tests against main Rules | 3 passed |
| Backend source TypeScript check and offline lock validation | Passed |
| Admin/Mobile changed-area analysis | No errors/warnings; style notices remain |
| Shared report/measurement model analysis | Clean |
| Final main Admin debug web build and standard Member ARM64 APK build | Passed |
| Independent review and follow-up | Findings fixed; no remaining important blockers |

There are 149 distinct passing focused cases above. The separate four-case coverage-render run repeats cases already counted. These results are scoped checks, not a claim that every repository test passes. The broad backend test-type check still reports existing object/DocumentData fixture errors in group-classes-coach-read.test.ts and a policy.games unknown-type error in reach-tap-participation.test.ts; production source typechecking passes.

## Run and verify

1. Open this main folder in Android Studio. Stop and rerun GainPath Admin — Chrome (localhost:7361), or hot restart its running session. A browser refresh alone does not recompile an old Flutter debug session.
2. Operations Calendar → Schedule: All coaches sits beside All branches. Existing selected-coach behavior remains.
3. Exercise Insights → Published content coverage: check aligned counts and status rows, including search and narrow layouts.
4. Hover a graph point and confirm its full date/category, value and units; on mobile, tap a point. Missing values remain unavailable rather than zero.
5. Reports: use the PDF action, inspect the structured preview, then Print / Save PDF and select Save as PDF in the browser dialog. Section exports use their selected section scope; the page-header export uses the whole displayed category/period.
6. Run GainPath Member Android from main. Member Workout report → Export PDF; Coach Earnings → Export statement. Check selected scope, save/open/cancel, and long content on the actual device.

The UI tool could not target a running Studio/GainPath window, so no runtime restart or signed-in live acceptance was claimed. Xiaomi7c4cbff is disconnected; the new main APK is built but not installed. Real-device picker/codec/export behavior and two-account media exchange remain physical acceptance.

## Evidence and retention

Original main files, three-way candidates, manifests, logs, renders and build products are retained under build/studio-combined-20261206. Calendar and chat backend preservation has its own before/candidate/applied records there. Do not reset, clean, or wholesale-copy either project to undo this integration.

Main APK: build/studio-combined-20261206/mobile/gainpath-combined-main-debug.apk
SHA-256: d30856a81dabde1699a59a5182ee5635bf5ca33411784332f5599476b23c67f8
Signer SHA-256: 38154139b51d8bbfed38fe1d673d2fbdaafb8ee5e3f8e60abb1fab95ef9f7450
