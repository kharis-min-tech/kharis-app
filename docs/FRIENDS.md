# Friends: People You May Know, contacts, shared notes and nudges

What Friends does, how it is built, and how to switch it on. The work is in
four pull requests, each built on the one before:

| # | Repo | Branch | What |
|---|---|---|---|
| 1 | Kharis-app-backend | `feature/friends-suggestions` | SQL for everything below; friends, requests, People You May Know, search, contacts, settings, shares and plan progress |
| 2 | Kharis-app-backend | `feature/friends-notes-nudges` (on 1) | Notes on the server, shared notes, nudges, scheduled delivery |
| 3 | kharis-app | `feature/friends-suggested` | The app on the friends API: Suggested for you, Find friends, contacts, Friends privacy |
| 4 | kharis-app | `feature/friends-nudges` (on 3) | Notes on the member's account, sharing notes, nudges |

Merge them in that order. The app works before the backend is deployed: it
checks whether `GET /api/friends` exists (without the session token, so the
check can never sign anyone out) and until it does, debug builds show sample
people and release builds keep the "Coming soon" tile.

## Switching it on

1. **Run the SQL** in the Supabase SQL editor: `docs/sql/friends.sql` in the
   backend repo. It only creates tables, indexes and functions. It never drops,
   alters or deletes anything that exists, and it is safe to run again. Row
   level security is on with no policies, and the functions are callable only
   with the API's secret key, as for `admin_actions`.
2. **Set the contacts secret** once (never change it afterwards: every stored
   contact would stop matching until members sync again):
   `openssl rand -hex 32 | npx wrangler secret put CONTACTS_PEPPER`.
   Without it, contacts answer 503 and the rest of Friends works.
3. **Deploy the backend.** Two cron triggers come with it (`wrangler.jsonc`):
   `17 * * * *` refreshes suggestions, `*/15 * * * *` delivers held nudges.
4. **Ship the app.** Friends switches itself on once the API answers.

## Guests

Friends needs an account. A guest who taps Friends is asked to create an
account or log in. Guests get no suggestions, see no one else's notes and
have no Send to friends; their own notes work as before.

## Invites

Friends and Find friends end with the member's invite link, to share or
copy; there is no code to type. The link is `https://kharis-app-47c49.web.app/f/<code>`:

- **App installed:** it opens the app (universal link / App Link), which
  offers "Send friend request". Signed out, the invite is kept and offered
  once they have an account.
- **No app:** the browser shows a page pointing to Google Play on Android
  and the App Store on iPhone. The App Store link needs the app's id in
  `AppLinks.appStoreUrl`; until then the iPhone page says to search for
  "Kharis Church".

Redeploy the web app so `/.well-known/apple-app-site-association` includes
`/f/*`.

## People You May Know

Worked out in Postgres (`refresh_friend_suggestions`), ahead of time, so it
scales: an hourly job refreshes up to 100 members whose suggestions are stale
or a day old, and a member's list is marked stale when their friendships,
findability or contacts change. The first visit works it out on the spot.

Like Instagram and Facebook, candidates come from several places and are
blended into one score:

| Signal | Weight |
|---|---|
| Any mutual friend | +2.0, so one mutual friend outranks the branch alone |
| Each mutual friend | +3.0 × 1 / ln(2 + their friend count) (Adamic-Adar: a mutual friend with few friends counts for more) |
| In your contacts, or many of the same contacts | +2.5 × strength, with a little daily randomness so they are sprinkled through |
| Same branch | +1.0 |
| Joined your branch in the last 14 days | +0.75 |

Then multiplied by:

- **activity**: 1.0 if active in the last 7 days, 0.8 in the last 30, 0.6 never
  seen, 0.4 older (inactive people rank lower, they are not hidden);
- **acceptance**: 0.6 to 1.4 by how often they accept requests, lowered by
  requests already waiting on them;
- **attention**: halved for every 5 times a card was shown without being added
  or removed, over the last 30 days.

One card in every five is someone from another branch who is findable by
everyone, picked at random each day, so the list does not only show people you
already know.

Never suggested: yourself, friends, anyone with a request waiting either way,
deleted accounts, anyone whose findability does not let you find them, and
anyone hidden. **Remove** the first time only takes the card off the list (it
could be an accident); from the second time it is hidden for 15 days. A
declined request or an ended friendship keeps both apart for 30 days.

Cards say why: up to three mutual friends by name ("Friends with Ade, Esther
and Grace"), a number past three ("5 mutual friends"), "From your contacts",
"New at Kharis London", or the branch. They show on Home under Moments and on Friends,
and keep loading as you scroll.

## Contacts

Phones never tell an app the owner's own number, and the number members type
in Edit Profile is not used. Instead, after the system's "Allow access to
contacts?" prompt, the phone's contacts are sent and kept **only as HMACs keyed
with `CONTACTS_PEPPER`**, which only the API holds (a plain hash of a phone
number can be reversed by trying every number). Two members match when:

- a contact's email is someone's verified sign-up email, or
- both allowed contacts and have at least 3 of the same people saved (numbers
  saved by more than 50 members, like the church office, are ignored).

Contacts are sent again at most weekly while access stays on, replaced each
time, and deleted when access is turned off or the account is deleted. Numbers
without a country code get the country of the member's branch. Non-members can
be invited by text, WhatsApp or any app.

## Findability and search

Each member chooses who can find them: **Everyone** (the default), **My
branch**, or **No one**. It applies to search, suggestions and contacts; a
friend code always works. It is asked once at the end of setting up a new
account (the "Finding friends" step, which also shows the first Suggested
for you), and can be changed in Friends and Settings.

Search matches the start of a first, last or display name from the first
letter, 10 at a time, friends first, then your branch. Results show first and
last name, photo and branch. Requests are limited to 30 a day.

## Notes

Message notepads, verse notes and general notes are now saved under the
member's account (`/api/notes`) as well as on the phone, so they follow them to
a new phone. The phone stays where notes are written, so it works offline.
A note is private until shared: with **all friends** or with **chosen
friends**, from Share on the notepad or on a verse note. Friends see shared
notes on the message's seek bar, as a bubble on the verse, and in Friends,
newest first, the rest scrolling after four. Deleting a note removes it for
them too.

## Nudges

A friend can be nudged about **today's reading** (marked read) or **the latest
message** (60 seconds of listening to it), or both, when they share their
progress, allow nudges and have not done it yet. The app tells the API when the
member does either (`POST /api/activity/today`), on their own date in their own
time zone.

- Each friend's page shows whether they have read today's passage and
  listened to the latest message.
- **Nudge** is one tap: it sends the set phrase for what is left (the
  reading, the message, or both), shown under the button. There is no
  free text and no encouragement messages.
- One nudge received a day.
- The phrases are fixed presets (`presets.js` in the backend, mirrored in
  `nudges.dart` in the app).
- Between 8am and 9pm in the friend's time zone it arrives at once as a phone
  notification and in their inbox; otherwise it waits for 8am.
- The friend replies in one tap ("Thanks for the nudge! 🙏", "On it! 👍"); the
  reply, friend requests and accepts go to the in-app inbox only.
- **Mute nudges from …** on a friend's page stops their nudges reaching
  you. They are never told: on their side the nudge still looks sent.

## Sample data

Until the friends backend is live, debug builds show sample people to
signed-in members. Every sample name ends in "Sample", Friends and Find
friends show a "Sample data" banner, and sample people carry a Sample tag.
Sample friends have a sample day, and nudging them sends nothing. Release
builds never see them.
Once the backend is live the app uses real data and the samples can be deleted
(`sample_friends.dart`).

## Endpoints

All signed-in (`Authorization: Bearer`), answering `{status, message, data}`.
Full shapes are in `/api-docs`.

| Endpoint | |
|---|---|
| `GET /api/friends` | Friends, requests both ways, friend code |
| `POST /api/friends/requests` | `{userId}` or `{code}`, at most 30 a day |
| `DELETE /api/friends/requests/{userId}` | Cancel a sent request |
| `POST /api/friends/{userId}/accept` · `/decline` · `/seen` | |
| `DELETE /api/friends/{userId}` | Unfriend |
| `GET /api/friends/suggestions?cursor=` | People You May Know, 10 a page |
| `POST /api/friends/suggestions/{userId}/dismiss` | Remove |
| `POST /api/friends/suggestions/seen` | Cards on screen |
| `GET /api/friends/search?q=&cursor=` | Search |
| `POST` · `GET` · `DELETE /api/friends/contacts` | Sync, read, forget contacts |
| `GET` · `POST /api/friends/shares`, `PATCH /api/friends/shares/{id}` | Shares and likes |
| `GET /api/friends/activity` | What friends are reading |
| `GET` · `PATCH /api/users/me/settings` | Findability, share progress, allow nudges |
| `POST /api/users/me/presence` | Active now, time zone |
| `GET /api/plans/progress`, `PUT` · `DELETE /api/plans/progress/{planId}` | Plan progress |
| `GET /api/notes`, `PUT` · `DELETE /api/notes/{id}`, `PUT /api/notes/{id}/sharing` | Notes |
| `GET /api/friends/notes?messageId=` / `?book=&chapter=` / `?friendId=` | Friends' shared notes |
| `POST /api/activity/today` | Read today / listened to the latest message |
| `GET /api/friends/progress` | Friends who can be nudged, and their day |
| `GET /api/nudges/presets`, `GET` · `POST /api/nudges`, `POST /api/nudges/{id}/reply` | Nudges |
| `GET /api/nudges/mutes`, `PUT` · `DELETE /api/nudges/mutes/{userId}` | Muting |

## Tables

`member_settings`, `friend_requests`, `friendships` (both ways),
`suggestion_hides`, `suggestion_impressions`, `friend_suggestions`,
`contact_hashes`, `notes`, `note_recipients`, `friend_shares`,
`plan_progress`, `friend_activity`, `daily_activity`, `nudges`,
`nudge_mutes`. Deleting an account removes everything in them
(`delete_friends_data`, called from `DELETE /api/users/me`).

## Still to do

- The App Store id for invite links (`AppLinks.appStoreUrl`).
- The privacy policy: church membership is special-category data under UK
  GDPR, and search, suggestions and contacts show who is a member.
- iOS `Podfile.lock` picks up `flutter_contacts` and `flutter_timezone` on the
  next `pod install`.
