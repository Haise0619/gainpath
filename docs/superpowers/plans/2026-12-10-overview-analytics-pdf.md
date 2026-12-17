# Overview Analytics PDF readability implementation

Goal: implement the user's approved summary + charts direction for Overview only.
Architecture: a typed Overview print projection uses the existing snapshot and BusinessDashboardMetrics; the existing immutable print model's barColumns supports accessible vector charts in HTML printing. CSV and other report projections remain unchanged. Production Firebase contracts are untouched.

Design: concise header and MYT scope, four key metric cards, factual executive summary, monthly recorded-value chart (year aggregation for >12 months), membership/coaching composition and booking-status chart, short basis/coverage note. No individual record dump, no invented comparisons or unsupported workout counts. Missing data stays unavailable. Explicit recorded-value versus settled-funds distinction is retained, including simulation provenance.

- [x] Add failing tests for populated, unavailable, zero, long-range, HTML safety and snapshot immutability.
- [x] Implement typed projection and compact SVG/card rendering; route only Overview PDF to it.
- [x] Run affected tests and analysis; generate representative HTML/PDF and visually inspect every page.
- [x] Build and update the already authorised Admin Hosting website; verify live asset hashes.

Primary files: overview_print_document.dart (new), reports_screen.dart, report_print_html.dart, overview_print_document_test.dart (new). Use canonical Studio project; staging edits are copied there before verification. No isolated worktree because canonical-project instructions override it.
