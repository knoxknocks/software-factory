Hot spots in this project:

- The user is always `claims.sub` from the JWT authorizer
  (`event["requestContext"]["authorizer"]["jwt"]["claims"]["sub"]`). Any user ID
  read from the path, query or body is a finding.
- Every DynamoDB key starts with `USER#<sub>`; a query or get without the caller's
  `sub` in the key can reach another user's data.
- Note text is personal data: never logged, never returned in error messages.
- CORS allows only the Amplify domain from `Config.ALLOWED_ORIGIN`, never `*`.
- `DELETE /account` deletes the caller's partition, then the Cognito user, in that
  order, and nothing else.
- The frontend keeps tokens in the Amplify Auth library's storage, never in
  `localStorage` code of our own; unsaved note text in `localStorage` is cleared on
  sign-out.
