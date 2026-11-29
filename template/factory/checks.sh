#!/usr/bin/env bash
# The repo's checks. Exit 0 only when the branch is fit to review.
#
# The gate runs this script from the main checkout with the job's worktree as
# the working directory. Keep it fast, deterministic and non-interactive: no
# watch modes, no prompts, nothing that rewrites files.
#
# As installed, it finds what to check each time it runs, in the repo root and
# in folders one level down (backend/, frontend/, ...):
#
#   pyproject.toml + uv.lock   uv sync --frozen; ruff check and ruff format --check
#                              if ruff is configured; mypy if configured; pytest if
#                              there are tests
#   package.json + lockfile    npm ci (or pnpm install --frozen-lockfile), then the
#                              package's lint, typecheck, test and build scripts,
#                              each if defined
#   cdk.json                   cdk synth --no-lookups (no AWS account needed)
#   go.mod                     gofmt, go vet, go test
#   Cargo.toml                 cargo fmt --check, clippy -D warnings, cargo test
#
# So it works in a new repo, and keeps working as the first issues add backend/
# or frontend/. It fails when:
#   - nothing was found to check (an empty branch never passes),
#   - a part found on the base branch is missing on this branch (deleting
#     package.json must not switch the frontend's checks off),
#   - a part can't be checked safely (say, a pyproject.toml without uv.lock).
#
# This file is yours (install.sh --upgrade never touches it). Review it once,
# and add what it can't guess in extra_checks below: services the tests need (a
# database, say), environment variables, migrations, end-to-end tests. Or
# replace it with a script written for your layout. Use read-only forms
# (`--check`, `--frozen`, `ci`), never `--fix`.
set -euo pipefail

ROOT="$PWD"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"  # the main checkout's factory/
BASE="$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["base_branch"])' \
        "$HERE/config.json" 2>/dev/null || echo main)"
export CI=1  # test runners (vitest, jest) run once instead of watching

# Add your own checks here. They run after the detected ones, from the repo root.
extra_checks() {
  :
}

# --------------------------------------------------------------------------

MARKERS="pyproject.toml package.json cdk.json go.mod Cargo.toml"
ran=0

fail() { echo "checks.sh: $*" >&2; exit 1; }
run() { echo "+ $*"; "$@"; }

# Folders to look in: the root and its direct subfolders, minus tooling.
skip_dir() {
  case "$1" in
    .*|node_modules|factory|architect|design|docs|dist|build|venv) return 0 ;;
  esac
  return 1
}
part_dirs() {
  echo .
  local d
  for d in */; do
    d="${d%/}"
    [ -d "$d" ] && ! skip_dir "$d" && echo "$d"
  done
  return 0
}

has() { [ -e "$1" ]; }
mentions() { grep -qs "$2" "$1"; }  # does file $1 mention $2

pkg_script() {  # is script $1 defined in ./package.json?
  python3 -c 'import json, sys; sys.exit(0 if sys.argv[1] in json.load(open("package.json")).get("scripts", {}) else 1)' "$1"
}

has_python_tests() {
  [ -n "$(find . -path ./.venv -prune -o -path ./node_modules -prune -o \
          \( -name 'test_*.py' -o -name '*_test.py' \) -print 2>/dev/null | head -1)" ]
}

check_python() {
  has uv.lock || fail "$1: pyproject.toml without uv.lock. Run \`uv lock\` and commit it, or edit factory/checks.sh for your tooling."
  run uv sync --frozen --quiet
  if has ruff.toml || has .ruff.toml || mentions pyproject.toml "ruff"; then
    run uv run ruff check .
    run uv run ruff format --check .
  fi
  if has mypy.ini || mentions pyproject.toml "\[tool.mypy\]"; then
    run uv run mypy .
  fi
  if has_python_tests; then
    run uv run pytest -q
  fi
}

check_node() {
  if has package-lock.json; then run npm ci --silent; pm=npm
  elif has pnpm-lock.yaml; then run pnpm install --frozen-lockfile --silent; pm=pnpm
  else fail "$1: package.json without package-lock.json or pnpm-lock.yaml. Commit the lockfile, or edit factory/checks.sh for your tooling."
  fi
  local s
  for s in lint typecheck test build; do
    if pkg_script "$s"; then run "$pm" run "$s"; fi
  done
}

check_cdk() {
  # A Python CDK app needs its dependencies: run inside the uv environment if there is one.
  if has uv.lock; then run uv run npx --yes aws-cdk@2 synth --quiet --no-lookups >/dev/null
  else run npx --yes aws-cdk@2 synth --quiet --no-lookups >/dev/null
  fi
}

check_go() {
  local unformatted
  unformatted="$(gofmt -l .)"
  [ -z "$unformatted" ] || fail "$1: gofmt would change: $unformatted"
  run go vet ./...
  run go test ./...
}

check_rust() {
  run cargo fmt --check
  run cargo clippy --all-targets -- -D warnings
  run cargo test
}

# 1. A part on the base branch must still be here (a branch can't dodge checks
#    by deleting a package.json). Skipped when there is no origin/<base> yet.
if git rev-parse --verify --quiet "origin/$BASE" >/dev/null; then
  while IFS= read -r path; do
    dir="$(dirname "$path")"
    [ "$dir" = . ] || ! skip_dir "$dir" || continue
    [ -e "$ROOT/$path" ] || fail "$path is on $BASE but missing on this branch, so its checks would be skipped. Restore it, or change factory/checks.sh on $BASE first."
  done < <(git ls-tree -r --name-only "origin/$BASE" | grep -E "^([^/]+/)?($(echo "$MARKERS" | tr ' ' '|' | sed 's/\./\\./g'))$" || true)
fi

# 2. Check every part found.
while IFS= read -r dir; do
  for marker in $MARKERS; do
    [ -e "$ROOT/$dir/$marker" ] || continue
    echo "== $dir ($marker)"
    case "$marker" in
      pyproject.toml) (cd "$ROOT/$dir"; check_python "$dir") ;;
      package.json)   (cd "$ROOT/$dir"; check_node "$dir") ;;
      cdk.json)       (cd "$ROOT/$dir"; check_cdk "$dir") ;;
      go.mod)         (cd "$ROOT/$dir"; check_go "$dir") ;;
      Cargo.toml)     (cd "$ROOT/$dir"; check_rust "$dir") ;;
    esac
    ran=$((ran + 1))
  done
done < <(cd "$ROOT" && part_dirs)

[ "$ran" -gt 0 ] || fail "nothing to check: no $MARKERS in the repo root or a folder one level down. Add code, or edit factory/checks.sh."

cd "$ROOT"
extra_checks
echo "checks.sh: $ran part(s) passed"
