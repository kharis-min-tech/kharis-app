# Backlog — agreed-future items (Aug 18 product call)

Design notes so these start from a shared understanding, not from zero.
None of these block the current release train.

## 1. Birthday pushes — ✅ shipped (server + groundwork)

What exists now:
- App collects optional `dob` + `phone` post-signup (Edit Profile; home card
  nudges until complete — signup itself stays minimal).
- App saves the device token to `users/{uid}.fcmToken` on sign-in/refresh.
- `pushBirthdays` scheduled function: daily 08:00 Europe/London, matches
  `dob` month-day, direct token push, `birthdayPushes/{date}` idempotency
  marker, dead-token pruning.

Future niceties: grouped "celebrating this week" digest for branch admins;
in-app confetti card on the member's own birthday. (Scale path done:
`pushBirthdays` queries an indexed `dobMMDD` field.)

## 2. Supabase ("superbizz") exploration

Context from the call: interest in a Postgres-backed alternative (Supabase)
hosted outside Google, for cost control and SQL ergonomics; the admin dev
uses MongoDB/Golang day-to-day and wants a comfortable backend.

Recommendation (short): **stay on Firestore for this app's core** —
realtime listeners power live status, admin instant-reflection and branch
scoping; FCM, Auth (SCRYPT hash import already done once), rules and the
five deployed workers are all Firebase-native. Re-platforming buys no member
-visible feature today.

Where Supabase *is* a good fit to trial first:
- The consolidated church-website Content Studio's *reporting* views
  (SQL aggregations Firestore is bad at: attendance trends, RSVP funnels).
- Any future relational data (rotas, follow-up pipelines).

Suggested spike (1 day, throwaway): mirror `events` + `rsvps` into a free
Supabase project via a scheduled export function; build one SQL dashboard
query; measure effort vs value. Exit criteria: written comparison of auth
model, rules parity, offline story, and egress costs before any commitment.

## 3. AI-assisted upload

Goal from the call: reduce the Sunday-admin burden when publishing sermons.
Sketch:
- Admin drops a raw recording link (or YouTube URL) into Content Studio.
- Worker fetches metadata; speech-to-text on the first minutes; an LLM
  proposes title, speaker, series, scripture reference, topic tags and a
  one-line summary; admin reviews and accepts (never auto-publish).
- Builds on the existing `searchYouTube` function + sermon write path;
  needs a transcription provider decision (cost per hour of audio) and a
  human-in-the-loop review screen in the studio.

First slice: "propose metadata from YouTube URL" only (no audio processing)
— title/speaker/series parsing is already 80% regex on our own naming
convention, LLM fills the rest.

## Tester feedback — round 1 (24 Aug, NJ + New Believers lead)

Quick fixes are on the working board (Fixes phase). Larger asks, roughly by leverage:

1. **In-app registrations hub** — events (50/20, LTBS, seminars), K-Groups, departments, baptism, baby dedication, Spiritual Maturity, testimonies. Single dynamic-form system covers all.
2. **"I AM KHARIS" personal journey** — milestones (joined, baptised, classes, department), prayer/reading streaks, reminders to pray. Pairs with birthday-worker infra + profile fields (dob/phone already added).
3. **Prayer features** — record/track own prayers, prayer network (share requests, see praying activity), verse memorisation.
4. **Offline downloads** for sermons (listen/view without data).
5. **Giving** — pledge tracking + self-set reminders (bank-copy + building-fund progress already shipped).
6. **AI** — FAQ/support bot; sermon translation + sign-language accessibility; post-sermon quizzes (Hebrew/Greek words).
7. **Content** — church history timeline, social links, privacy/GDPR page, branch location data completeness (only Phase 2 + Chatham maps work — CMS data, not code).
8. **Playlists** — creation exists but discoverability poor; add explicit "New playlist" entry.

Notes: video = youtube_player_iframe, so in-app watching **does count toward YouTube viewership** (keep). Sermon coverage gaps (Phase 2 vs London) are catalogue/CMS-side, not app-side.

## Message player: would-adds (Dec 2026 player research)

Worth doing after the player redesign, not part of it. The research and
mock-ups are on the "Kharis message player options" design canvas.

1. **Smart resume.** After a pause, resume a little before where the member
   stopped, so they hear the end of the sentence again instead of landing
   mid-thought. Sermons are dense (scripture, numbered points), so this
   matters more for us than for music. Established apps:
   - Pocket Casts rewinds 10 s after a pause over 5 minutes, 15 s over an
     hour, 30 s over a day.
   - AntennaPod rewinds 3 s over a minute, 10 s over an hour, 20 s over a
     day.
   - Overcast (Smart Resume, 2018) rewinds a few seconds and lands in a gap
     between words, so it never restarts mid-word.

   Suggested strategy:
   - Scale with the pause: none under 1 minute, 3 s over 1 minute, 10 s
     over 1 hour, 20 s over a day (AntennaPod's curve; Pocket Casts users
     report its longer jumps as "rewinding too far").
   - Land on the start of the sentence being spoken, using the transcript's
     timings where a message has one (our version of Overcast's silence
     trick, with no audio analysis), never more than the scaled amount
     plus 10 s.
   - Only for a member's own pause, a lock-screen or headphone pause, or
     reopening a message later. Never after a seek, a skip, the sleep
     timer's fade (that one should rewind to where the fade began), or a
     finished message.
   - On by default, with a switch in More. Screen readers hear "Resumed 10
     seconds back".

2. **Real waveform.** Draw the player's waveform from the message's own
   audio instead of a seeded pattern. A backend job measures each message's
   loudness once (BBC's open-source `audiowaveform`) and stores about 100
   values per message; the app fetches those (a few hundred bytes) and scales
   them so the quietest bar keeps a minimum height and the loudest fills the
   bar. Decoding on the phone would mean downloading the whole recording
   first, which is too costly on data. Until a message has values, it keeps
   today's seeded waveform.

3. **Undo a big seek.** An accidental drag of the seek bar loses the
   member's place. Overcast shows a small button that undoes a seek; ours
   could appear for a few seconds after any jump of more than a minute.

4. **Mini player and tabs shrink together on scroll.** iOS 26's system
   pattern (Apple Music, Pocket Casts): the bar collapses to a slim strip
   while scrolling to give content room. Skipped for now because Android
   (including Apple's own Android app) keeps them separate; revisit if the
   floating nav ever feels crowded.

5. **Sleep timer extras.** Shake the phone to restart the countdown while
   the timer runs, and restart the last timer automatically when play is
   pressed within 5 minutes of it stopping (both Pocket Casts).
