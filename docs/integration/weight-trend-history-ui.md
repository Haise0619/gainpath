# Weight Trend and History UI — 8 December 2026

Canonical main: C:/Users/Ngzhe/StudioProjects/gainpath. Scope is the two requested sections and their client display projections. No Firebase schema, Functions, Rules, API contracts, recording validation or post-workout check-in changes. Existing BMI calculation/markup/helper matches the preserved before snapshot.

## Delivered behavior

- Material 3 ColorScheme-based rounded cards retain the purple theme, adapt to dark/light and narrow screens, and use neutral gain/loss colors.
- Trend shows latest recorded weight, selected-period difference, 7D/1M/3M/All, a straight line with faint solid fill, actual-point selection with full MYT date/time, and real highest/lowest/average. No spline, inferred points or fabricated weights.
- Empty/single histories do not render a meaningless date axis. Loading and errors are distinguished from empty saved history. A selected range without records has a separate empty state.
- Chart points and bounds retain raw UTC epochs. Explicit axis-label formatting converts to MYT exactly once, bypassing Syncfusion device-local formatting. Date bounds are measured endpoints (a one-minute pad only when multiple timestamps coincide). Y bounds add at least 0.5 kg or 15% of observed spread.
- 7D begins at MYT midnight six days before today. 1M/3M start at MYT midnight on the corresponding calendar date one/three months earlier, clamped to the month's last day. Ranges end at now. All includes all available valid historical measurements. Range changes and View all reuse existing guarded pagination to read remaining records; partial results are explicitly labeled while loading/failing, and Load remaining history is available.
- History retains separate same-day records, newest first, scale icons, strong value contrast, complete MYT timestamps and source attribution. Deltas compare adjacent actual history records, independent of chart filter. Five newest records are previewed; View all expands the existing list. Thin theme dividers replace black lines. No data is removed or profile overwritten.

## Changed files

| File | Purpose |
| --- | --- |
| apps/mobile/lib/features/analytics/domain/weight_trend_report.dart | Deterministic range/statistics and MYT formatting projection |
| apps/mobile/lib/features/analytics/presentation/member/weight_tracking_sections.dart | Isolated trend/history UI, chart and point selection |
| apps/mobile/lib/features/analytics/presentation/member/body_metrics_screen.dart | Replace only old sections and reuse existing history pagination |
| apps/mobile/test/weight_trend_report_test.dart | Empty, single, flat, gain/loss, same-day, MYT and month/year calculations |
| apps/mobile/test/weight_tracking_sections_test.dart | UI states, raw epochs/MYT ticks, point selection, filters, expansion, contrast and renders |
| apps/mobile/test/weight_trend_pagination_test.dart | All fetches existing pages with every record retained and zero profile writes |
| apps/mobile/test/weight_history_report_ui_test.dart | Adapt existing page regressions to redesigned sections |
| tools/install-weight-trend-android.cjs | Guarded in-place update with APK/data preservation and verification |
| docs/superpowers/plans/2026-12-08-weight-trend-ui.md | Scope and verified completion checklist |

## Verification

43 focused tests pass across the above UI/projection/pagination tests and existing measurement repository, check-in and Goal suites. Scoped analysis: no issues. Android arm64 debug build: successful. Independent review identified a device-timezone double conversion; a failing regression reproduced it, raw-epoch/explicit-MYT formatting fixed it, and final review found no remaining important defects. Light/dark render artifacts were inspected with bundled app fonts. Evidence: build/weight-trend-ui-20261208; source hashes and unchanged BMI proof: source-verification.json. Screenshot fixture values exist only in tests, not production.

Final APK installed and launched on the idle Xiaomi 7c4cbff. Existing signer, UID, data directory, first-install identity and all 104 inventoried files/shared preferences were preserved; the previous APK was backed up. Installed APK hash matches the verified candidate (1538eafb5eefc3da7af8f9346667802409527dd1bd7400ee3a5e5a7b32470623). Installation evidence: build/weight-trend-ui-20261208/phone/verification.json. Real-device interaction with the user's history remains an acceptance step. No production records were created for verification.
