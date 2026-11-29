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

# 5. unconfigured gate fails loudly
if (cd "$R" && bash factory/checks.sh) 2>/dev/null; then fail "unconfigured checks.sh passed"; fi
pass "unconfigured checks.sh fails"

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
