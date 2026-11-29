# Architecture: Countdown Notes

The design the builder builds within. The architect (`/architect`) writes and
updates it through design pull requests, from `design/requirements.md`. Build jobs
read it but can't change it: it is in `protected_paths`.

## Purpose

A web app that shows each signed-in user the days left to their goal date and
keeps one plain-text note per day. One countdown per user, no sharing, no
notifications (see Out of scope in `design/requirements.md`).

## Context

```mermaid
flowchart LR
  user([User in a browser]) --> amplify[Amplify Hosting<br/>React app]
  user --> cognito[Cognito user pool<br/>sign-up, sign-in]
  amplify -. JWT .-> api[API Gateway HTTP API]
  api --> lambdas[Lambda functions<br/>Python 3.12]
  lambdas --> ddb[(DynamoDB<br/>countdown-notes table)]
```

## Requirements coverage

| Requirement | Met by |
|-------------|--------|
| U1 | Cognito user pool, used from the frontend with the Amplify Auth library |
| U2, U6, F1, F3, F6 | `countdown-api` Lambda; `PROFILE` item in DynamoDB |
| U3, F2 | Days left computed in the browser from the countdown and the browser clock; the API returns dates only |
| U4, U5, U7, F4, F5 | `notes-api` Lambda; one `NOTE#<date>` item per day |
| F7, NFR-4 | API Gateway JWT authorizer; every key starts with the caller's Cognito `sub`, taken from the token, never from the request |
| NFR-1, NFR-7 | Serverless only: Lambda, HTTP API and on-demand DynamoDB cost nothing while idle |
| NFR-2 | One DynamoDB `GetItem` or `Query` per request; small Lambdas with no heavy imports; static frontend on Amplify's CDN |
| NFR-3 | Autosave with retry and an unsaved-changes banner in the frontend; DynamoDB point-in-time recovery |
| NFR-5 | Every resource in ap-southeast-1 |
| NFR-6 | Account deletion removes the user's partition (see Data) |

## Components

| Component | What it does | Runs on | Code |
|-----------|--------------|---------|------|
| Frontend | Sign-in, countdown view, note editor, settings | Amplify Hosting, deployed from the S3 bucket `countdown-notes-<env>-web` | `frontend/` |
| Auth | Sign-up, sign-in, tokens | Cognito user pool `countdown-notes-<env>` | `backend/infra/stacks/auth_stack.py` |
| API | Routes requests, checks the JWT | API Gateway HTTP API `countdown-notes-<env>` with a Cognito JWT authorizer | `backend/infra/stacks/api_stack.py` |
| `countdown-api` | Read and save the user's countdown | Lambda, Python 3.12, arm64, 256 MB, 10 s timeout | `backend/countdown-api/` |
| `notes-api` | Read, list, save and delete notes | Lambda, Python 3.12, arm64, 256 MB, 10 s timeout | `backend/notes-api/` |
| Data | Countdowns and notes | DynamoDB table `countdown-notes-<env>`, on demand, PITR on | `backend/infra/stacks/data_stack.py`; models in each function's `common/models.py` |

## Data flows

U3, opening the app:

```mermaid
sequenceDiagram
  participant B as Browser
  participant A as API Gateway
  participant C as countdown-api
  participant D as DynamoDB
  B->>A: GET /countdown (Authorization: Bearer JWT)
  A->>A: verify JWT with Cognito
  A->>C: event with claims.sub
  C->>D: GetItem pk=USER#sub, sk=PROFILE
  D-->>C: title, start_date, months, end_date, time_zone
  C-->>B: 200 countdown
  B->>B: days left = end_date - today in time_zone
```

U4, saving today's note:

```mermaid
sequenceDiagram
  participant B as Browser
  participant N as notes-api
  participant D as DynamoDB
  B->>B: user types; wait 1 s after the last keystroke
  B->>N: PUT /notes/2026-12-01 {text}
  N->>N: date is a real date, between start_date and today (F5)
  N->>D: PutItem pk=USER#sub, sk=NOTE#2026-12-01
  N-->>B: 200 {updated_at}
  B->>B: show "Saved 10:42"
```

## Data

One DynamoDB table, `countdown-notes-<env>`, on-demand capacity, encrypted with
the AWS-owned key, point-in-time recovery on.

| Item | `pk` | `sk` | Attributes |
|------|------|------|------------|
| Countdown | `USER#<sub>` | `PROFILE` | `title`, `start_date` (YYYY-MM-DD), `months` (1–60), `end_date`, `time_zone` (IANA name), `updated_at` |
| Note | `USER#<sub>` | `NOTE#<YYYY-MM-DD>` | `text` (≤ 10,000 chars), `created_at`, `updated_at` |

Access patterns:

| Pattern | Operation |
|---------|-----------|
| Get the user's countdown | `GetItem` pk, sk=`PROFILE` |
| Save the countdown | `PutItem` pk, sk=`PROFILE` |
| Get one day's note | `GetItem` pk, sk=`NOTE#<date>` |
| List notes in a date range (calendar view) | `Query` pk, sk `BETWEEN NOTE#<from> AND NOTE#<to>` |
| Save or delete a note | `PutItem` / `DeleteItem` pk, sk=`NOTE#<date>` |
| Delete an account | `Query` pk, then `BatchWriteItem` deletes |

`end_date` is stored, not computed on read, so every client shows the same date
(F1). It is recomputed whenever `start_date` or `months` changes.

## Interfaces

All routes need a valid Cognito JWT. The user is always `claims.sub` from the
authorizer, never a value in the path or body. Request and response bodies are
pydantic models in each function's `common/models.py`.

| Route | Lambda | Body | Responses |
|-------|--------|------|-----------|
| `GET /countdown` | `countdown-api` | | 200 countdown; 404 if none yet |
| `PUT /countdown` | `countdown-api` | `{title, start_date, months, time_zone}` | 200 countdown with `end_date`; 400 if `months` is outside 1–60 or the time zone is unknown |
| `GET /notes?from=&to=` | `notes-api` | | 200 `[{date, text, updated_at}]`, at most 366 days per call |
| `GET /notes/{date}` | `notes-api` | | 200 note; 404 if none |
| `PUT /notes/{date}` | `notes-api` | `{text}` | 200 `{date, updated_at}`; 400 if the date is in the future, before `start_date`, or the text is too long |
| `DELETE /notes/{date}` | `notes-api` | | 204 |

## Outside services

None. Cognito and Amplify are AWS services in the same account and region.

## Failure handling

- A failed save: the frontend keeps the text in local storage, shows "Not saved,
  retrying", and retries with backoff (1 s, 2 s, 4 s, then every 30 s). The banner
  stays until a save succeeds (NFR-3).
- DynamoDB throttling: boto3's standard retry mode, 3 attempts; then 503 to the
  client, which retries as above.
- A deleted or corrupted note: point-in-time recovery restores the table to any
  second in the last 35 days.

## Security

- Sign-in through Cognito; access tokens last 1 hour, refresh tokens 30 days.
- Each Lambda has its own IAM role with only the DynamoDB actions it uses, on this
  table only.
- Note text is never logged. Logs carry the request ID, route, status and the
  user's `sub`.
- CORS allows only the Amplify app's domain.
- API Gateway throttling: 20 requests a second steady, 50 burst, per stage.

## Decisions

### 2026-11-30: Compute days left in the browser
- Context: "today" depends on the user's time zone and changes at midnight.
- Decision: the API returns dates; the browser computes days left and the day
  number from the stored `time_zone`.
- Why: the count updates at midnight without an API call, and the API stays free
  of clock logic. Given up: a server-side "days left" for future reminders.

### 2026-11-30: One table, keyed by user
- Context: two kinds of data, both always read for one user.
- Decision: a single table with `pk = USER#<sub>`.
- Why: every request is one `GetItem` or `Query`, and deleting an account is one
  partition. Given up: nothing needed at this scale.

### 2026-11-30: Two Lambda functions, not one per route
- Context: six routes over two kinds of data.
- Decision: `countdown-api` and `notes-api`, each routing by method and path.
- Why: matches the one-folder-per-function layout in `AGENTS.md` without six
  near-identical functions. Given up: per-route IAM scoping.

### 2026-11-30: Cognito for sign-in
- Context: notes are personal (F7, NFR-4), and the requirements name no
  identity system.
- Decision: a Cognito user pool, with API Gateway's built-in JWT authorizer.
- Why: no custom auth code, and the authorizer rejects bad tokens before any
  Lambda runs. Given up: social sign-in, which can be added to the pool later.

### 2026-11-30: Amplify Hosting deployed from S3
- Context: the constraints name S3 and Amplify for the frontend.
- Decision: CI builds the Vite app, uploads `dist/` to the S3 bucket
  `countdown-notes-<env>-web`, and starts an Amplify Hosting deployment from it.
- Why: Amplify gives HTTPS, a CDN and atomic deploys with rollback; the S3 bucket
  keeps every build. Given up: Amplify's Git-connected builds, so CI stays the one
  place builds happen.

## Milestones

- M1 Walking skeleton: infrastructure, sign-in, and `GET`/`PUT /countdown`
  showing days left on a bare page.
- M2 Notes: the note editor for today with autosave, then past days.
- M3 Polish: calendar view, settings, account deletion.

## Rules for new work

- New AWS services, tables or outside APIs need a person's decision first.
- Every key starts with `USER#<sub>` from the token.
- All resources in ap-southeast-1, named `countdown-notes-<env>-<name>`.
