# Admin Transactions Business Upgrade Implementation Plan

**Goal:** Accurate authorized transaction exploration, financial indicators, detail and CSV using the existing payment ledger.

**Architecture:** Read every existing server cursor page into an ephemeral session-scoped view. Never publish partial totals. Apply one query to table, indicators and export. Reuse existing detail and reconciliation commands and routes. No deployment or payment mutation.

**Tech stack:** Existing Flutter Admin, Firebase callable repository, gainpath_ui CSV export.

**Spec:** User's eight-section Admin Transactions upgrade request, 27 November 2026.

## Constraints and backend findings

- The existing callable authorizes current verified organization Admins; these Admins have organization-wide payment read permission. Branch choices come only from that authorized response. Membership has no branch attribution; do not assign its Member's branch.
- Cursor source reads are server paginated, but filtered sorting/paging is necessarily client side with this backend. State this limitation; no unapproved backend deployment.
- Existing list projections include Billplz/Xendit bills and full-refund results, verified timestamps and current booking status, but omit some provider/branch IDs. Search only returned supported references. Do not claim absent fields/events.
- Full sequential reads are live, not an atomic accounting snapshot. Error, revocation, repeated cursors, duplicate rows or safety-limit exhaustion fail closed and hide totals/export.
- Malaysia UTC+8 calendar days, inclusive start/exclusive end; explicitly select Created or Paid date. No fabricated paid date for pending payments.
- Cleared payments excluding completed refunds, active pending amounts, provider-completed full refunds and unresolved attention cases are separate measures. Pending and refunded amounts are not revenue.

## Tasks

- [x] Implement and test date/query/status/summary/CSV projection and complete cursor loading.
- [x] Add compact filter toolbar, clickable indicators, sortable paged table and export to Transactions and Reconciliation; retain distinct Refund Requests surface.
- [x] Retain existing authorized details/actions; improve timestamps, reconciliation reasons and related Booking/Member Membership navigation through existing authorized screens.
- [x] Verify authorization cancellation, multi-page search/totals/export, date boundaries and detail interaction with focused tests; run Admin build and scoped analysis.
- [x] Integrate scoped files into active project, preserving unrelated changes; document remaining backend limits.

## Verification and remaining limitations — 28 November 2026

Read-only field-masked inspection found 30 sandbox records (16 Billplz, 14 Xendit), including five membership records without branch attribution and three expired coaching checkouts. No identifiers, names, amounts or credentials were printed by inspection. No financial records were changed.

47 affected Admin tests and 24 backend tests pass. Scoped Dart analysis and TypeScript compilation pass. Admin release build passes. Review corrections preserve search/page through detail drawers and normalize removed branch selections after refresh.

The existing backend read validator rejects expired coaching records. A narrow local read-only compatibility patch and two regressions are prepared; mutation validators remain unchanged. **No backend deployment was performed.** Until that patch is approved and deployed, the existing history may fail complete reads; the page shows an error and disables totals/export rather than showing partial values.

True server-side filtered sorting/pagination and atomic aggregation remain unavailable. The implementation reads up to 1,000 existing cursor pages, then filters/sorts/pages the complete result locally. Exceeding that safety bound fails closed. Branch choices use only projected branch names; the existing projection omits branch IDs, so identically named branches cannot be distinguished. Search includes Member name/ID, transaction/booking ID, bill ID and refund references exposed by the current source. Missing provider references and historical events are never inferred. Date ranges describe a Created or Paid transaction cohort, not refund cash-flow dates or settlement revenue.

Refund Requests retains its existing separate review surface and scoped queue summaries. This change adds no ledger, index, Rules, provider configuration or payment/refund processing changes. Browser acceptance is left to the owner per their instruction.

## Review focus

- Mid-load access revocation must discard accumulated records.
- A repeated cursor or duplicate record must never produce double-counted totals.
- Paid-date selection excludes absent timestamps, even for cleared historical records.
- Spreadsheet formula values must be escaped in CSV.
- Refresh or action failure cannot leave old financial totals presented as current.
