- Handlers stay thin; rules live in `common/countdown.py` and `common/notes.py` as
  plain functions with tests.
- Request and response bodies are pydantic models; no dicts across module
  boundaries.
- The date rules have one implementation each: F1 in `common/countdown.py`, F2 in
  `frontend/src/lib/days.ts`. A second copy anywhere else is a finding.
- Tests use moto for DynamoDB and never mock the pynamodb models.
