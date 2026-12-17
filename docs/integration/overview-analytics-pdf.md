# Overview Analytics PDF — 10 December 2026

Overview PDF now uses a typed summary projection rather than printing every CSV row. It includes four key metric cards, a factual summary, monthly recorded-value bars (annual aggregation above 12 months), value composition, booking statuses, and short scope/coverage definitions. All chart values are printed and remain vector graphics. Empty/unavailable states do not invent data or draw meaningless zero trends. Full CSV export is unchanged. Other PDF projections are unchanged.

Account metrics are current census. Unified booking activity retains mixed source date bases: existing bookings by creation date; FYP appointments by scheduled start. Recorded value includes existing eligible test-payment receipts and FYP simulated value where applicable; it is not settled funds, net income or payouts. No backend/schema/Rules or business records changed.

Validation: 22 Overview/print/Business Dashboard tests passed; scoped analysis has zero errors/warnings and two pre-existing brace-style infos. Chrome printed six synthetic fixtures (populated, empty, unavailable, unified, 12-month and multi-year); all pages were rendered and inspected, spanning 1–2 pages per report. These are layout fixtures, not production account acceptance. Real Firebase Release build passed. Independent review's date-basis issue was corrected and verified.

Published to https://gainpath-admin-0619.web.app . Hosting version: `sites/gainpath-admin-0619/versions/3b323e4287ab7389`. Online index.html, flutter_bootstrap.js and main.dart.js hashes match this exact build. Actual authenticated account export was not performed.

Verify: hard refresh Admin, open Reports > Overview, choose a date range, Export PDF, inspect metric cards and charts, then Print / Save PDF. CSV continues to contain the full available projection.
