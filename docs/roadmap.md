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

## Positioning (Ian, 2026-06-07)
- Vid-e-Note is a **GENERAL-USE telestrator for anybody** — NOT coach-only. Anyone
  drawing on video: coaches, teachers teaching film, editors, etc. Coaches/film
  teachers may benefit most, but copy must stay general. (Cinematic sample footage
  is on-message for this; don't force a sports frame.)

## Marketing context
- Price changed $4.99 → $0.99 on 2026-06-06 (income push, impulse-buy positioning).
- Framing pass DONE 2026-06-07: 3 captioned 6.9" lead frames in
  marketing/screenshots/en-US/ (01 "Draw on any video", 02 "Pen, shapes & angles",
  03 "No subscription. Nothing uploaded"), general-use copy, black+yellow brand.
  Preview at marketing/preview/appstore-preview.html.
- Open: subtitle/keywords not tracked in repo (pull from ASC). Inner footage is the
  cinematic sample — swap for a real clip anytime (general positioning means it's fine).
