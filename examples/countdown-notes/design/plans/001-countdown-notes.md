# Plan: Countdown Notes

Builds the first release in three milestones: a walking skeleton that shows days
left (I1 to I5), daily notes (I6 to I8), then the calendar, settings and account
deletion (I9 to I11).

## I1: Add the CDK app with the DynamoDB table and Cognito user pool
Requirements: NFR-4, NFR-5, NFR-6
Architecture: Components; Data
Depends on: none
Size: S
Deploy: before I2 starts (the API stack references the table and user pool)

Create `backend/infra/` with `app.py`, `stacks/config.py` (env name, account,
region ap-southeast-1) and two stacks:

- `data_stack.py`: the `countdown-notes-<env>` table with `pk` and `sk` string
  keys, on-demand billing, point-in-time recovery, `RemovalPolicy.RETAIN` in prod.
- `auth_stack.py`: the `countdown-notes-<env>` user pool with email sign-in and an
  app client for the frontend (no secret).

Done when `cdk synth -c env=dev` succeeds and a test asserts both resources and
their settings in the synthesized template.

## I2: Add the HTTP API with the JWT authorizer and the countdown-api function
Requirements: U2, U6, F1, F3, F6, F7
Architecture: Interfaces; Data flows (U3)
Depends on: I1
Size: M

Add `api_stack.py`: an HTTP API with a Cognito JWT authorizer, CORS, stage
throttling (20 steady, 50 burst), and the `countdown-api` Lambda (Python 3.12,
arm64, 256 MB, 10 s) with read and write access to the table only.

Add `backend/countdown-api/` with `GET /countdown` and `PUT /countdown` as in
Interfaces. The user comes from `claims.sub`. `end_date` follows F1, including the
last-day-of-month rule; validate `months` (1 to 60) and the IANA time zone.

Done when unit tests cover F1's month-end cases (31 Jan + 1 month, leap years),
validation errors, a missing countdown (404), and a request with no `sub` (401).

## I3: Scaffold the React + Vite frontend with sign-in
Requirements: U1, NFR-4
Architecture: Components (Frontend, Auth)
Depends on: I1
Size: S

Create `frontend/` (React, TypeScript strict, Vite) with sign-up and sign-in pages
using the Amplify Auth library against the I1 user pool. Signed-out users only see
these pages. Add `src/api/client.ts`, which attaches the access token to every
request.

Done when Vitest tests cover the signed-out redirect and the token header, and
`npm run build` succeeds.

## I4: Show the countdown on the home screen
Requirements: U2, U3, F2, F3
Architecture: Data flows (U3); Decisions (compute days left in the browser)
Depends on: I2, I3
Size: M

Home screen: if `GET /countdown` returns 404, show the setup form (title, start
date defaulting to today, months 1 to 60, end date previewed before saving);
otherwise show "<n> days to <title>", the end date and "day <x> of <total>". After
the end date, show "<n> days since <title>". Compute days in the countdown's
`time_zone`, and recompute at local midnight.

Done when tests cover the count on the start date, the end date (0, "today"), the
day after, and a time zone where the date differs from UTC.

## I5: Deploy the frontend to Amplify Hosting from S3
Requirements: NFR-2
Architecture: Decisions (Amplify Hosting deployed from S3)
Depends on: I3
Size: S

Add `web_stack.py`: the `countdown-notes-<env>-web` S3 bucket (private,
versioned) and an Amplify Hosting app. Add a CI workflow that builds `frontend/`,
uploads `dist/` to the bucket and starts an Amplify deployment from it. Set the
API's CORS origin to the Amplify domain.

Done when the workflow runs on the main branch and the synthesized template has the
bucket, the Amplify app and the CORS origin.

## I6: Add the notes-api function
Requirements: U4, U5, U7, F4, F5, F7
Architecture: Interfaces; Data
Depends on: I2
Size: M

Add `backend/notes-api/` with the four note routes in Interfaces, and wire them
into the HTTP API with table access for this function only. Reject future dates and
dates before `start_date` (read from the `PROFILE` item) with 400, and text over
10,000 characters. `GET /notes` returns at most 366 days. Never log note text.

Done when unit tests cover each route, each 400 case, another user's note being
unreachable, and a log line containing no note text.

## I7: Write today's note with autosave
Requirements: U4, NFR-3
Architecture: Data flows (U4); Failure handling
Depends on: I4, I6
Size: M

Under the countdown, add a text area for today's note. Save 1 second after the last
keystroke and show "Saved <time>". Keep unsaved text in local storage; on failure
show "Not saved, retrying" and retry with backoff as in Failure handling, until a
save succeeds.

Done when tests cover the debounce, a failed then successful save, and text
restored from local storage after a reload.

## I8: Read and edit past notes
Requirements: U5, U7, F5
Architecture: Interfaces
Depends on: I7
Size: S

Add a list of the countdown's days with notes (newest first, from `GET /notes`).
Selecting a day opens the same editor for that date, with a delete button. Days
after today are not selectable.

Done when tests cover opening, editing and deleting a past note, and a future date
being rejected.

## I9: Add a calendar view of notes
Requirements: U5
Architecture: Access patterns (list notes in a date range)
Depends on: I8
Size: S

Add a month calendar from the start date to the end date, marking days with
notes. It loads one month at a time with `GET /notes?from=&to=`. Selecting a day
opens its note.

Done when tests cover the month boundaries and the marked days.

## I10: Add settings to change the countdown
Requirements: U6, F3, F6
Architecture: Interfaces (`PUT /countdown`)
Depends on: I4
Size: S

A settings page to change the title, start date, length in months and time zone.
Notes stay attached to their dates; if the new start date is later than existing
notes, say that those notes are kept but fall outside the countdown.

Done when tests cover each change and the warning.

## I11: Delete an account and its data
Requirements: NFR-6
Architecture: Access patterns (delete an account); Security
Depends on: I6
Size: M

Add `DELETE /account` to `countdown-api`: delete every item in the caller's
partition with `Query` and `BatchWriteItem` (retrying unprocessed items), then
delete the Cognito user. Add a "Delete my account" button in settings with a typed
confirmation.

Done when tests cover a partition with more than 25 items, unprocessed items being
retried, and the Cognito user being deleted last.
