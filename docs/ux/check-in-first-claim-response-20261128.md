# Daily check-in first-claim response correction

User screenshot showed First Check-in achievement alongside failed claim/zero balance. Targeted authorized read of the confirmed signed-in account shows28November08:18:02MYT claim persisted,50points,one-day streak,firstbadge. No account/claim/points writes performed during diagnosis.

Exact deployed backend generated claimedTodaytrue with availablePoints50 on first claim because it used the pretransaction receipt to compute remaining offer. Strict mobile parser rejected contradictory response and retained preclaim UI. Independent authoritative achievements showed the real saved badge.

Correction changes only returned availablePoints to use snapshot.claimedToday. Existing50point policy,Premium bonus,idempotency,authorization and transaction writes unchanged.23focusedbackend tests/source+testtypechecks;21mobile parsing/host/achievement tests pass. No production mobile change or APK needed. Cloud source-only appCheckInCommand release evidence recorded separately. Do not retry/manualaward to repair an already saved claim; refresh authoritative overview.
