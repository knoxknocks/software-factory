This project is Countdown Notes: a React web app and a Python serverless API on
AWS (ap-southeast-1) where each signed-in user keeps one countdown and one note per
day.

- Anything touching sign-in, tokens, the JWT authorizer, CORS, or which user's data
  a request can reach is `security`, and high risk.
- Changes to `backend/infra/` (CDK stacks, IAM, the table, the user pool, Amplify
  hosting) are `infra`.
- Changes to the DynamoDB keys, item attributes or the pynamodb models are `data`.
- Changes to `frontend/` pages or components are `ui`.
- Changes to listing or querying many notes (`GET /notes`, the calendar) are
  `performance`.
- The date rules (F1 end date, F2 days left, F5 which days can have notes) are easy
  to get wrong around month ends and time zones: rate changes to them at least
  medium risk.
