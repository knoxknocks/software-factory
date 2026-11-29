#!/usr/bin/env bash
# Smoke test: install into a throwaway git repo and check the result.
#   bash tests/test_install.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1" >&2; exit 1; }

# 1. no project-specific text leaked into the template
if grep -rniE "yh-better-auth|aurora|dynamodb|argon|knoxknocks|seahyh|whentimestoodstill|identity provider|\bbe/|\bfe/" "$HERE/template" --include='*' -l | grep -v __pycache__ \
     | grep -v '/template/factory/lenses/[a-z]*\.md$' | grep .; then
  fail "project-specific text found in template/ (files above)"
fi
pass "template has no project-specific text"
# lens placeholders may quote another project, but only inside their HTML comment
for f in "$HERE"/template/factory/lenses/*.md; do
  [ "$(basename "$f")" = README.md ] && continue
  python3 - "$f" <<'PY' || fail "$f: project-specific text outside the placeholder comment"
import re, sys
text = re.sub(r"<!--.*?-->", "", open(sys.argv[1]).read(), flags=re.S)
sys.exit(1 if re.search(r"yh-better-auth|aurora|dynamodb|argon|identity provider|\bbe/", text, re.I) else 0)
PY
done
pass "lens placeholders keep example text inside their comment"
! grep -rn "^model: fable" "$HERE/template/.claude/agents" || fail "an agent still uses fable"
pass "no agent uses fable"

# 2. install into a fresh repo
R="$T/repo"; mkdir "$R"; git -C "$R" init -q; git -C "$R" -c user.email=t@t -c user.name=t commit -q --allow-empty -m init
"$HERE/install.sh" "$R" --no-labels >/dev/null
for f in factory/bin/job factory/bin/gate factory/bin/route factory/checks.sh factory/config.json \
         factory/dashboard.html factory/lenses/README.md .claude/skills/factory/SKILL.md AGENTS.md design/architecture.md design/requirements.md \
         architect/bin/design .claude/agents/architect.md .claude/skills/architect/SKILL.md \
         .claude/agents/intake.md .claude/agents/builder.md .claude/agents/approver.md \
         .claude/agents/spec-writer.md .claude/agents/reviewer-code.md .claude/agents/reviewer-security.md; do
  [ -e "$R/$f" ] || fail "missing $f"
done
[ -x "$R/factory/bin/job" ] && [ -x "$R/architect/bin/design" ] && [ -x "$R/factory/checks.sh" ] || fail "scripts not executable"
grep -qxF "/factory/jobs/" "$R/.gitignore" && grep -qxF "/architect/jobs/" "$R/.gitignore" && grep -qxF "/.worktrees/" "$R/.gitignore" || fail ".gitignore entries"
pass "install copies everything and ignores runtime state"

# 3. idempotent
out="$("$HERE/install.sh" "$R" --no-labels)"
echo "$out" | grep -q "0 written" || fail "second install wrote files: $out"
pass "install is idempotent"

# 4. upgrade keeps your files, refreshes the engine
python3 - "$R" <<'PY'
import json, sys, pathlib
p = pathlib.Path(sys.argv[1]) / "factory/config.json"
c = json.loads(p.read_text()); c["concurrency"] = 2; p.write_text(json.dumps(c))
PY
echo "# mine" >> "$R/factory/checks.sh"
echo "# stale" >> "$R/.claude/agents/intake.md"
"$HERE/install.sh" "$R" --upgrade --no-labels >/dev/null
python3 -c "import json,sys;assert json.load(open('$R/factory/config.json'))['concurrency']==2" || fail "upgrade overwrote config.json"
grep -q "# mine" "$R/factory/checks.sh" || fail "upgrade overwrote checks.sh"
! grep -q "# stale" "$R/.claude/agents/intake.md" || fail "upgrade did not refresh the agent"
pass "upgrade keeps config/checks/lenses and refreshes the engine"

# 5. the installed checks.sh finds what to check. Fake tools log their calls; the
#    script runs as the gate runs it: the main checkout's copy, inside a worktree.
FAKE="$T/fakebin"; mkdir "$FAKE"; export CHECKS_LOG="$T/checks.log"
cat > "$FAKE/tool" <<'SH'
#!/usr/bin/env bash
echo "$(basename "$0") $*" >> "$CHECKS_LOG"
if [ -n "${FAKE_FAIL:-}" ] && [[ "$(basename "$0") $*" == *"$FAKE_FAIL"* ]]; then exit 1; fi
SH
chmod +x "$FAKE/tool"
for t in uv npm pnpm npx go gofmt cargo; do ln -s tool "$FAKE/$t"; done
I="$T/installed"; mkdir "$I"; git -C "$I" init -q; git -C "$I" -c user.email=t@t -c user.name=t commit -q --allow-empty -m init
"$HERE/install.sh" "$I" --no-labels >/dev/null   # fresh copy of the shipped checks.sh
W="$T/work"; O="$T/origin.git"; git init -q --bare -b main "$O"
mkdir "$W"; git -C "$W" init -q -b main; git -C "$W" remote add origin "$O"
checks() { : > "$CHECKS_LOG"; (cd "$W" && PATH="$FAKE:$PATH" bash "$I/factory/checks.sh") >"$T/out" 2>&1; }
logged() { grep -qxF "$1" "$CHECKS_LOG" || fail "checks.sh didn't run \`$1\` (ran: $(tr '\n' ';' < "$CHECKS_LOG"))"; }

if checks; then fail "checks.sh passed with nothing to check"; fi
grep -q "nothing to check" "$T/out" || fail "empty repo: wrong message: $(cat "$T/out")"

mkdir -p "$W/backend/tests" "$W/frontend"
printf '[project]\nname = "b"\n\n[tool.ruff]\nline-length = 100\n' > "$W/backend/pyproject.toml"
touch "$W/backend/uv.lock" "$W/backend/tests/test_a.py" "$W/frontend/package-lock.json"
echo '{"scripts": {"lint": "x", "test": "x", "build": "x"}}' > "$W/frontend/package.json"
checks || fail "backend + frontend should pass: $(cat "$T/out")"
for c in "uv sync --frozen --quiet" "uv run ruff check ." "uv run ruff format --check ." "uv run pytest -q" \
         "npm ci --silent" "npm run lint" "npm run test" "npm run build"; do logged "$c"; done
! grep -qE "mypy|typecheck" "$CHECKS_LOG" || fail "ran a check that isn't configured"

FAKE_FAIL="ruff check" checks && fail "a failing ruff check (mid-part) passed the checks"
FAKE_FAIL="pytest" checks && fail "a failing pytest passed the checks"
FAKE_FAIL="npm run build" checks && fail "a failing build passed the checks"

git -C "$W" add -A; git -C "$W" -c user.email=t@t -c user.name=t commit -q -m base; git -C "$W" push -q origin main
rm "$W/frontend/package.json"
if checks; then fail "deleting a part that's on main switched its checks off"; fi
grep -q "frontend/package.json is on main but missing" "$T/out" || fail "missing part: wrong message: $(cat "$T/out")"
git -C "$W" checkout -q -- frontend/package.json

mkdir "$W/api"; echo '[project]' > "$W/api/pyproject.toml"
if checks; then fail "pyproject.toml without uv.lock passed"; fi
grep -q "api: pyproject.toml without uv.lock" "$T/out" || fail "no uv.lock: wrong message: $(cat "$T/out")"
pass "checks.sh discovers parts, runs their checks, and fails when it should"

# 6. the factory's own tests run in the installed repo
(cd "$R" && python3 -m unittest discover -s factory/tests -q) >/dev/null 2>&1 || fail "installed factory tests failed"
(cd "$R" && python3 -m unittest discover -s architect/tests -q) >/dev/null 2>&1 || fail "installed architect tests failed"
pass "installed factory tests pass"

# 7. scripts at least start
for s in job gate route; do
  python3 -m py_compile "$R/factory/bin/$s" || fail "$s does not compile"
done
python3 -m py_compile "$R/architect/bin/design" || fail "design does not compile"
pass "scripts compile"

# 8. sample_repo/ shows a current install: every engine file matches template/
#    (the files a user fills in, checks.sh and the lenses, may differ)
S="$HERE/sample_repo"
while IFS= read -r -d '' f; do
  rel="${f#"$HERE/template/"}"
  case "$rel" in
    factory/checks.sh|factory/lenses/*.md) [ "$rel" = factory/lenses/README.md ] || { [ -e "$S/$rel" ] || fail "sample_repo is missing $rel"; continue; } ;;
  esac
  cmp -s "$f" "$S/$rel" || fail "sample_repo/$rel differs from template/$rel: copy it over"
done < <(find "$HERE/template" -type f ! -name '*.pyc' ! -path '*/__pycache__/*' -print0)
for f in AGENTS.md design/requirements.md design/architecture.md design/plans/001-countdown-notes.md; do
  [ -e "$S/$f" ] || fail "sample_repo is missing $f"
done
for line in "/factory/jobs/" "/architect/jobs/" "/.worktrees/"; do
  grep -qxF "$line" "$S/.gitignore" || fail "sample_repo/.gitignore lacks $line"
done
(cd "$HERE/template" && python3 - "$S/design/plans/001-countdown-notes.md" <<'PY') || fail "sample_repo's plan doesn't parse"
import importlib.machinery, importlib.util, sys
loader = importlib.machinery.SourceFileLoader("d", "architect/bin/design")
spec = importlib.util.spec_from_loader("d", loader); m = importlib.util.module_from_spec(spec); loader.exec_module(m)
m.parse_plan(open(sys.argv[1]).read())
PY
pass "sample_repo matches the template"
echo "all good"
