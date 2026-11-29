# Countdown Notes

A personal web app that counts down the days to a goal date and keeps one note per
day. Each signed-in user sees only their own countdown and notes.

The factory's agents read this file first. Keep it short and exact: every line
should save an agent from guessing.

## Architecture

The big decisions live in `design/architecture.md`; read it before adding a function,
a table or any AWS resource. In short:

- Backend: API Gateway HTTP API with a Cognito JWT authorizer, two Python 3.12
  Lambda functions (`countdown-api`, `notes-api`), one DynamoDB table. Infra is CDK
  (Python) in `backend/infra/`. Region ap-southeast-1 only.
- Frontend: React + TypeScript, built with Vite, deployed to Amplify Hosting from
  the S3 bucket `countdown-notes-<env>-web`.
- A new AWS service, a new table or a new third-party API is a decision for a
  person: say so in the spec's Boundaries under Escalate.

## Layout

```
backend/
  countdown-api/            GET/PUT /countdown, DELETE /account
    lambda_function.py      the handler: parse the event, route, call common/, return
    common/
      config.py             Config: every environment variable, read once
      models.py             pynamodb models and pydantic request/response models
      countdown.py          end-date and validation rules (F1, F3)
    requirements.txt
  notes-api/                GET/PUT/DELETE /notes/{date}, GET /notes
    lambda_function.py
    common/
      config.py
      models.py
      notes.py              date rules (F5) and text limits (F4)
    requirements.txt
  tests/
    conftest.py             shared fixtures: Lambda context, API Gateway events, moto table
    requirements.txt
    countdown-api/test_countdown_api.py
    notes-api/test_notes_api.py
  infra/                    CDK app: app.py, stacks/{data,auth,api,web}_stack.py, stacks/config.py
frontend/
  src/
    components/             reusable UI pieces
    pages/                  one component per route: Home, Note, Calendar, Settings, SignIn
    api/                    typed functions that call the backend; client.ts adds the token
    lib/days.ts             days-left and day-number maths (F2)
design/
  requirements.md           what the system must do (you write it)
  architecture.md           decisions and the reasons behind them (the architect writes it)
  plans/                    the architect's issue plans
```

## Setup

```bash
cd backend && python -m venv .venv && . .venv/bin/activate
pip install -r tests/requirements.txt
for f in */requirements.txt; do pip install -r "$f"; done
cd ../frontend && npm ci
```

## Run locally

- Backend: no local server; run a function through its tests.
- Frontend: `cd frontend && npm run dev -- --port <port>` (Vite). The builder and
  the ux/ui reviewers pass the port the factory gives them. Set
  `VITE_API_URL` and the Cognito IDs in `frontend/.env.local` to the dev stack's
  outputs; never commit that file.

## Validation

What `factory/checks.sh` runs, so everyone agrees on "passing":

```bash
cd backend && ruff check . && ruff format --check . && pytest -q tests
cd backend/infra && cdk synth -c env=dev --quiet >/dev/null
cd frontend && npm ci --silent && npm run lint && npx tsc --noEmit && npm test -- --run && npm run build
```

## Backend style

- **Handler stays thin.** `lambda_handler(event, context)` reads the route and the
  caller's `sub` from `event["requestContext"]["authorizer"]["jwt"]["claims"]`,
  parses the body into a pydantic model, calls `common/`, and returns. Rules live in
  `common/` as plain functions, so tests can call them without an event.
- **The user is always the token's `sub`.** Never read a user ID from the path,
  query or body.
- **Functions by default.** Use a class only for a pynamodb or pydantic model.
- **Typed data, not dicts.** Request and response bodies are pydantic models in
  `common/models.py`.
- **Config.** `common/config.py` has one `Config` class that reads every
  environment variable once (`TABLE_NAME`, `ALLOWED_ORIGIN`). Nothing else reads
  `os.environ`.
- **DynamoDB only through pynamodb models** in `common/models.py`: `ProfileModel`
  and `NoteModel`, both on the one table, with `pk` and `sk` as in
  `design/architecture.md`. No boto3 table calls.
- **Dates.** Dates are `datetime.date`, stored as `YYYY-MM-DD`. "Today" always uses
  the countdown's `time_zone` (`datetime.now(ZoneInfo(tz)).date()`), never the
  server's clock alone.
- **Logging and tracing.** Powertools `Logger` and `Tracer(service="<function-name>")`.
  Never log note text, tokens or email addresses.
- **Errors.** Return 400 with a short message for validation errors, 404 when an
  item doesn't exist; let anything else raise (API Gateway returns 500).
- **No dead code.** Delete code instead of commenting it out.

## Backend tests

- pytest, one file per function: `backend/tests/<function-name>/test_<function_name>.py`.
- Group tests in classes by behaviour (`class TestEndDate:`), with names that state
  the behaviour (`test_31_january_plus_one_month_is_28_february`).
- DynamoDB through moto (`mock_aws`) with the real table definition from a
  fixture; never mock the pynamodb models.
- Build events with `make_http_event(method, path, sub, body)` from `conftest.py`.
- Every bug fix starts with a test that fails.

## Frontend style

- TypeScript strict mode; no `any`.
- Function components and hooks only. One component per file, named like the file.
- Calls to the backend go through `src/api/`; components never call `fetch`.
- Sign-in through the Amplify Auth library; `src/api/client.ts` attaches the
  access token to every request.
- Days-left maths lives in `src/lib/days.ts` and uses the countdown's `time_zone`.
- Tests use Vitest and React Testing Library, next to the component. Test what the
  user sees.

## Conventions

- A new function, environment variable or resource updates
  `design/architecture.md` (through `/architect`) and this file.
- Never commit `.env.local` or any secret.
- Never log note text.
