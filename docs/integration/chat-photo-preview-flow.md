# Photo send correction and preview flow — 7 December 2026

Canonical project: C:/Users/Ngzhe/StudioProjects/gainpath.

## Failure and correction

The prior regional routing gap was fixed, and production logs show reservation requests reaching Singapore successfully. The remaining upload policy exceeded Cloud Storage's two-document Firestore lookup budget. Earlier emulator tests did not expose that production limit. Firebase documents this constraint at https://firebase.google.com/docs/storage/security/rules-conditions .

Staging now reads only the immutable server reservation and current user lifecycle document. The verified owner can create only the reserved path/type/size before expiry. Full current membership, organization, branch, account and send-window checks remain authoritative at reservation and again at finalization; staged bytes never become a message without those checks. A membership change can leave only a short-lived private staged object, subject to existing quotas and orphan cleanup.

Published objects deny direct client reads/writes. The App Check authenticated attachment callable checks current identity, Firestore lifecycle barrier, participant/conversation, finalized attachment metadata and current Coach branch before returning a bounded 1MiB range. No public download token or signed URL is created. Mobile assembles private temporary bytes with account checks between chunks and cleans them on close/cancel/failure. Images/videos retain the existing validation/size/duration limits.

## Photo flow

Attach → Photo → full-screen image preview with optional caption → explicit Send. Cancellation before Send uploads nothing. Sending shows a thumbnail/progress bubble in the conversation. Failed or uncertain sends retain the same reservation/caption for Retry; finalization remains idempotent. The sender sees a local thumbnail after success. Private viewing uses the authenticated download path. Preview closes on account change. One attachment per message remains supported; this is a WhatsApp-style send interaction, not every WhatsApp media feature.

## Verification and delivery

- Exact staged backend package: 27 tests pass, including private range authorization, invalid offsets, suspended membership and stale-session rejection.
- Exact live Rules candidate: 3 isolated emulator tests pass; production lookup budget is also checked structurally (reservation + user only).
- Mobile: 15 routing/repository/upload/preview/retry/private-download/video lifecycle tests pass.
- Additional visual test: normal and 200% caption text previews render at 360px; both images inspected.
- Source TypeScript check and Android build pass. Changed Mobile analysis has no errors/warnings (three brace-style notices).
- Independent review found no important blockers; explicit lifecycle consistency check was added following its feedback.
- Only pairChatMediaCommand and chat-file Rules were released. Actual deployed archive matches 29 candidate files; 89 unrelated functions are unchanged. Rollback source, previous Rules and deployment evidence are retained in build/chat-photo-flow-20261207.
- Installed and launched in place on idle Xiaomi7c4cbff. APK SHA256: 50d9a7c7fb8df01a450b851e85df22765685c54b9bcba5c74f3349479ce0b199. Existing signer, UID10302, data directory, first-install timestamp and all103 inventoried files/shared-preferences remain unchanged; previous APK retained. No uninstall or data clear.

No real message was sent to Jackson or another person by the agent. Final real-photo exchange remains user acceptance: unlock the updated app, select a photo, add an optional caption in preview and tap Send. Confirm one message appears and the other account can open it. Do not treat a build/test/launch as evidence of that real exchange.

The broad formatter initially touched16 unrelated files;11 were restored only after token-level semantic equality verification. Five remaining files have formatting-only changes, recorded in build/chat-photo-flow-20261207/format-scope.json; their behavior was preserved.
