# Vid-e-Note Roadmap

## QA findings 2026-06-06 (full report: ~/fsu/90-System/QA-Reports/CoachFilm/2026-06-06-1727.md)
- ~~DECISION PENDING~~ DECIDED + FIXED + VERIFIED ON DEVICE 2026-06-07 (Ian:
  "It should be a warm restart" → "this all worked" on ianPad). SessionStore
  persists video + annotations + playback across cold starts. Verified on the
  iPad Air M3: import → draw → swipe-up/reap → reopen restores identically;
  Sample reset stays pristine. Commit 381f970. Ships with the next update.
- Low: onboarding pager doesn't swipe, no Back (buttons only).
- UX note: Clean Feed/AirPlay works only via system mirroring (auto external-display scene) —
  undiscoverable in-app; consider a "mirroring active" hint.
- Logged here because Linear free tier is at the issue cap.

## Marketing context
- Price changed $4.99 → $0.99 on 2026-06-06 (income push, impulse-buy positioning).
- Listing is the thinnest in the family: 2 raw iPhone shots (6.5"), 1 iPad, no captions,
  no preview video. Captioned framing pass approved by Ian 2026-06-06 — pending.
