# Requirements: Countdown Notes

A personal web app that counts down the days to a goal date and lets the user
keep a short journal entry for each day of the countdown.

## Problem and goals

People working towards a date (a launch, an exam, a year of training) want to see
how many days are left and record what each day was like. Today they use a phone
calendar for the count and a separate notes app for the journal, and the two never
line up.

Success looks like:

- A user sets up a countdown in under a minute.
- The home screen shows the days left as soon as it loads.
- Writing today's note takes one tap and a few words, and is never lost.

## Users and outside systems

- Signed-in user: sets up their countdown, reads the count, writes and reads
  daily notes. Each user sees only their own data.
- No outside systems in the first release.

## Use cases

- U1: A new user signs up with email and password and signs in.
- U2: A user creates a countdown: a title, a start date (default today) and a
  length in whole months (1 to 60). The app shows the end date before they save.
- U3: A user opens the app and sees "<n> days to <title>", the end date, and
  which day of the countdown today is ("day 42 of 365"), within 2 seconds.
- U4: A user writes or edits the note for today. It saves automatically as they
  type, and they see when it was last saved.
- U5: A user picks any earlier day of the countdown, from a calendar or a list,
  and reads or edits that day's note.
- U6: A user changes the countdown's length or start date. Existing notes stay
  attached to their dates.
- U7: A user deletes a note.

## Functional requirements

- F1: The end date is the start date plus the chosen number of calendar months.
  When that day doesn't exist (31 January plus one month), the end date is the
  last day of the month (28 or 29 February).
- F2: Days left = end date minus today, in whole days, in the user's time zone.
  On the end date it shows 0 ("today"); after it, the app shows "<n> days since
  <title>".
- F3: "Today" follows the user's time zone, set from the browser when the
  countdown is created and changeable in settings.
- F4: There is at most one note per user per date. A note is plain text, up to
  10,000 characters.
- F5: Notes can be written for any date from the start date to today. Future
  dates can't have notes.
- F6: Each user has one active countdown. Creating a new one replaces the
  settings of the old one; notes are kept.
- F7: A user can only read and change their own countdown and notes.

## Non-functional requirements

- NFR-1 Volume: up to 1,000 users in the first year, each writing about one note
  a day. Peak 20 requests a second.
- NFR-2 Latency: the home screen shows the count within 2 seconds on a 4G phone;
  saving a note takes under 500 ms at the API.
- NFR-3 Availability: 99.5% monthly. A failed save must be visible to the user
  and retried; a note is never silently lost.
- NFR-4 Security: sign-in required for everything except the sign-in page. Notes
  are personal data: encrypted at rest and in transit, never logged.
- NFR-5 Compliance and residency: all data stays in ap-southeast-1 (Singapore).
- NFR-6 Retention: notes are kept until the user deletes them or their account.
  Deleting an account deletes all its data within 30 days.
- NFR-7 Cost: under USD 20 a month at 1,000 users; nothing that costs money while
  idle beyond storage.

## Constraints

- AWS only, region ap-southeast-1.
- Backend: Python 3.12 on AWS Lambda behind API Gateway. Data in DynamoDB.
- Frontend: React and TypeScript, built with Vite, deployed with AWS Amplify
  Hosting from an S3 bucket.
- Infrastructure as code with AWS CDK (Python).
- Follow the layout and style in `AGENTS.md`.

## Out of scope

- Several countdowns at once per user.
- Sharing countdowns or notes with other people.
- Reminders or notifications.
- Rich text, images or attachments in notes.
- Mobile apps (the web app must work well on a phone browser).
- Export and import.

## Open questions

- Should users be able to change their email address? (Assume not in the first
  release.)
- Should editing a past note be allowed for ever, or locked after some days?
  (Assume allowed for ever.)
