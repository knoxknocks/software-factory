- One table, keys exactly as in `design/architecture.md`: `pk = USER#<sub>`,
  `sk = PROFILE` or `NOTE#<YYYY-MM-DD>`.
- All access through `ProfileModel` and `NoteModel` (pynamodb); no boto3 table calls.
- Dates are stored as `YYYY-MM-DD` strings so `sk BETWEEN` ranges sort correctly;
  any other date format in a key is a bug.
- `end_date` is stored and recomputed whenever `start_date` or `months` changes.
- No scans. Every read is a GetItem or a Query on the caller's partition.
- `GET /notes` returns at most 366 days per call.
- Batch deletes retry unprocessed items until none are left.
