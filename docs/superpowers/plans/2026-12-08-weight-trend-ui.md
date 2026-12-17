# Weight Trend and History UI implementation plan

User-approved detailed specification: only Weight Trend/History UI and client projections; canonical Studio main. Reuse Syncfusion, Material 3 ColorScheme, MemberMeasurement and existing pagination. No recording/BMI/backend/API changes.

Design: purple straight-line and faint solid area chart inside one card, current weight and selected-range change, 7D/1M/3M/All controls, real-date bounded domain, point selection with MYT timestamp, real extrema/average. No chart for zero/single records. History is a neutral five-row preview with inline View All and existing older-page action. Partial loaded history is explicitly identified and filters can request existing pagination. No status inference from gain/loss.

- [x] Add deterministic range/statistics projection tests (empty/single/equal/increase/decrease/same-day/month/year/MYT boundaries).
- [x] Implement projection and isolated WeightTrackingSections widget; wire only existing trend/history area.
- [x] Verify UI empty/single/filter/selection/expand/light-dark/narrow-large-text behavior; update obsolete UI expectations.
- [x] Scoped analysis, focused regressions, Android build; record results and remaining device acceptance.

Evidence: build/weight-trend-ui-20261208. No new packages or cloud changes.
