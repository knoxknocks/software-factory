#!/usr/bin/env bash
# The repo's checks. Exit 0 only when the branch is fit to review.
#
# The gate runs this script from the main checkout with the job's worktree as
# the working directory. Keep it fast, deterministic and non-interactive: no
# watch modes, no prompts, nothing that rewrites files.
#
# In a new repo the first issues create backend/ and frontend/, so each part runs
# only once its folder exists. Once both exist, every part always runs.
set -euo pipefail

ROOT="$PWD"
ran=0

# Backend: lint, format check, tests (DynamoDB through moto, no AWS needed).
if [ -d "$ROOT/backend" ]; then
  cd "$ROOT/backend"
  python -m venv .venv >/dev/null
  . .venv/bin/activate
  pip install --quiet -r tests/requirements.txt
  for f in */requirements.txt; do pip install --quiet -r "$f"; done
  ruff check .
  ruff format --check .
  pytest -q tests
  ran=1
fi

# Infra: the CDK app synthesizes without deploying.
if [ -d "$ROOT/backend/infra" ]; then
  cd "$ROOT/backend/infra"
  pip install --quiet -r requirements.txt
  npx --yes aws-cdk@2 synth -c env=dev --quiet >/dev/null
fi

# Frontend: lint, types, tests, build.
if [ -d "$ROOT/frontend" ]; then
  cd "$ROOT/frontend"
  npm ci --silent
  npm run lint
  npx tsc --noEmit
  npm test -- --run
  npm run build
  ran=1
fi

# A branch with no code at all has nothing to check: fail rather than pass empty.
[ "$ran" = 1 ] || { echo "checks.sh: no backend/ or frontend/ to check" >&2; exit 1; }
