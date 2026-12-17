# Shared Member–Coach chat redesign

Canonical target: C:/Users/Ngzhe/StudioProjects/gainpath. User specification is the approved scope: purple Material3 shared chat UI and client-only photo interaction. No backend/schema/API/security/eligibility/refund changes or deployment.

## Existing capabilities

PairChatMessage supports senderRole system and attachments with captions. Peer avatar URL is absent: render initials only. Reuse PairSessionCard detail action, existing file selector, installed camera package, private media repository, frozen upload controller and full-screen pinch zoom viewer. Add a client capture page without new dependencies. Unknown legacy notices must not be guessed from arbitrary member text; existing system roles are authoritative.

## File ownership and steps

- [ ] Shared shell: pair_chat_screen.dart + presentation helpers. Initials/name/role header, compact session banner, consecutive bubbles, system notices, date/timestamps/composer. Keep permissions/history/scroll behavior.
- [ ] Inline images: pair_chat_attachment.dart + scoped cache. Authenticated deduplicated temporary download, leases across bubble/viewer, loading/error/retry, original aspect ratio bounded thumbnail, pinch zoom; preserve video and legacy descriptors.
- [ ] Camera and preview: pair_chat_photo_camera.dart + pair_chat_media_preview.dart. Camera/Gallery choice, explicit reselect/cancel/send and supported caption; never upload before confirmation. Keep video capability.
- [ ] Integrate and test Member/Coach text, photo choose/cancel/success/failure/retry, cached viewer, historical loading and read-only/account change. Render narrow/large-text layouts; scoped analysis/build.
- [ ] Independent review, list changed files/reused components/test results and unresolved compatibility. No real recipient messages sent by agent.

Retain original touched files under build/chat-redesign-20261207/before. Preserve unrelated edits. User explicitly requires UI/client-only changes; report any backend need before taking such action.
