#!/usr/bin/env bash
# verify.sh — single entry point for checking DiplomacyClient (see specs/opspec.md, BINDING verify-script).
#
#   ./verify.sh --specs   check the spec files only (OpSpec STAGE 1)
#   ./verify.sh --fast    spec checks, typecheck, lint, unit tests
#   ./verify.sh --full    everything: --fast plus build, artifact checks, all scenario tiers
#                         (default when no flag is given). Writes .verify/report.json
#
# Exit code 0 means no check failed. A SKIP is never a pass: the last line counts skips.

set -u
cd "$(dirname "${BASH_SOURCE[0]}")" || exit 2

MODE="full"
case "${1:-}" in
  ""|--full) MODE="full" ;;
  --fast)    MODE="fast" ;;
  --specs)   MODE="specs" ;;
  -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
  *) echo "usage: ./verify.sh [--specs | --fast | --full]" >&2; exit 2 ;;
esac

SPEC=specs/spec.md
OPSPEC=specs/opspec.md
SCEN=specs/scenarios.md

pass=0; fail=0; skip=0
results=()

now_ms() { date +%s%3N 2>/dev/null || echo 0; }

record() { # name status detail
  local name=$1 status=$2 detail=${3:-}
  case $status in
    PASS) pass=$((pass+1)) ;;
    FAIL) fail=$((fail+1)) ;;
    SKIP) skip=$((skip+1)) ;;
  esac
  if [ -n "$detail" ]; then printf '%-5s %s -- %s\n' "$status" "$name" "$detail"
  else printf '%-5s %s\n' "$status" "$name"; fi
  results+=("$name|$status|$detail")
}

json_escape() { printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'; }

# ---------------------------------------------------------------- spec checks

check_files() {
  local missing=""
  for f in README.md "$SPEC" "$OPSPEC" "$SCEN" verify.sh; do
    [ -f "$f" ] || missing="$missing $f"
  done
  if [ -z "$missing" ]; then record "required files exist" PASS
  else record "required files exist" FAIL "missing:$missing"; fi
}

check_sections() { # every name in the SECTIONS block of a spec has a "## Name" heading
  local file=$1 label=$2
  [ -f "$file" ] || { record "$label sections" FAIL "$file not found"; return; }
  local names
  names=$(awk '/^SECTIONS:/{f=1;next} f&&/^```/{exit} f{print}' "$file" | tr ',' '\n' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//' | grep -v '^$')
  if [ -z "$names" ]; then record "$label sections" FAIL "no SECTIONS block found"; return; fi
  local missing="" n
  while IFS= read -r n; do
    grep -qE "^## $n[[:space:]]*$" "$file" || missing="$missing $n"
  done <<< "$names"
  if [ -z "$missing" ]; then record "$label sections" PASS
  else record "$label sections" FAIL "missing headings:$missing"; fi
}

check_sec_refs() { # every [SEC:X] or [SEC:X.N] in scenarios.md resolves to a heading in spec.md
  local bad="" ref
  while IFS= read -r ref; do
    [ -z "$ref" ] && continue
    if [[ $ref == *.* ]]; then
      grep -qE "^### ${ref//./\\.}([[:space:]]|$)" "$SPEC" || bad="$bad [SEC:$ref]"
    else
      grep -qE "^## $ref[[:space:]]*$" "$SPEC" || bad="$bad [SEC:$ref]"
    fi
  done < <(grep -o '\[SEC:[A-Za-z0-9_.]*\]' "$SCEN" "$SPEC" 2>/dev/null | sed 's/.*\[SEC:\(.*\)\]/\1/' | sort -u)
  if [ -z "$bad" ]; then record "all [SEC:...] references resolve" PASS
  else record "all [SEC:...] references resolve" FAIL "dangling:$bad"; fi
}

check_scenario_numbers() { # numbered once, in order, starting at 1
  local file=$1 label=$2
  local nums
  nums=$(grep -oE '^SCENARIO [0-9]+:' "$file" | grep -oE '[0-9]+')
  if [ -z "$nums" ]; then record "$label scenario numbering" FAIL "no scenarios found"; return; fi
  local expect=1 n bad=""
  while IFS= read -r n; do
    [ "$n" -eq "$expect" ] || { bad="expected $expect, found $n"; break; }
    expect=$((expect+1))
  done <<< "$nums"
  if [ -z "$bad" ]; then record "$label scenario numbering" PASS "$((expect-1)) scenarios"
  else record "$label scenario numbering" FAIL "$bad"; fi
}

check_scenario_tiers() { # every scenario header names a tier
  local bad
  bad=$(grep -E '^SCENARIO [0-9]+:' "$SCEN" | grep -vE '\[(SMOKE|AFFECTED|FULL)\]' | cut -d: -f1 | tr '\n' ' ')
  if [ -z "$bad" ]; then record "every scenario has a tier" PASS
  else record "every scenario has a tier" FAIL "no tier on: $bad"; fi
}

check_scenarios_append_only() { # existing scenario lines may not change (BINDING scenario-immutability)
  if ! git rev-parse --git-dir >/dev/null 2>&1; then
    record "scenarios are append-only" SKIP "not a git repository"; return
  fi
  local base
  base=$(git describe --tags --abbrev=0 2>/dev/null || git rev-list --max-parents=0 HEAD 2>/dev/null | tail -1)
  if [ -z "$base" ] || ! git cat-file -e "$base:$SCEN" 2>/dev/null; then
    record "scenarios are append-only" SKIP "no earlier version of $SCEN to compare"; return
  fi
  local removed
  removed=$(git diff "$base" -- "$SCEN" | grep -E '^-[^-]' | head -3)
  if [ -z "$removed" ]; then record "scenarios are append-only" PASS "base $base"
  else record "scenarios are append-only" FAIL "lines removed or changed since $base"; fi
}

# ---------------------------------------------------------------- code checks

have_script() { # name in package.json scripts
  [ -f package.json ] && grep -qE "\"$1\"[[:space:]]*:" package.json
}

run_npm() { # check-name script-name
  local name=$1 script=$2
  if [ ! -f package.json ]; then record "$name" SKIP "no package.json yet"; return; fi
  if ! have_script "$script"; then record "$name" SKIP "no \"$script\" script in package.json"; return; fi
  if [ ! -d node_modules ]; then record "$name" SKIP "node_modules missing, run npm install"; return; fi
  local out
  if out=$(npm run --silent "$script" 2>&1); then record "$name" PASS
  else record "$name" FAIL "npm run $script failed"; printf '%s\n' "$out" | tail -15 | sed 's/^/        /'; fi
}

check_artifacts() { # from spec.md BuildAndRun
  if [ ! -d dist ]; then record "build artifacts" SKIP "dist/ not built"; return; fi
  local missing=""
  [ -f dist/index.html ] || missing="$missing dist/index.html"
  ls dist/assets/*.js >/dev/null 2>&1 || missing="$missing dist/assets/*.js"
  if [ -d dist-server ]; then
    [ -f dist-server/main.js ] || missing="$missing dist-server/main.js"
  elif have_script "build:server"; then
    missing="$missing dist-server/"
  fi
  if [ -d dist-lib ]; then
    [ -f dist-lib/index.js ]   || missing="$missing dist-lib/index.js"
    [ -f dist-lib/index.d.ts ] || missing="$missing dist-lib/index.d.ts"
  elif have_script "build:lib"; then
    missing="$missing dist-lib/"
  fi
  if [ -z "$missing" ]; then record "build artifacts" PASS
  else record "build artifacts" FAIL "missing:$missing"; fi
}

# ---------------------------------------------------------------- run

started=$(now_ms)
echo "verify.sh mode=$MODE"

check_files
check_sections "$SPEC" "spec.md"
check_sections "$OPSPEC" "opspec.md"
check_sec_refs
check_scenario_numbers "$SCEN" "scenarios.md"
check_scenario_tiers
check_scenarios_append_only

if [ "$MODE" != "specs" ]; then
  run_npm "typecheck" typecheck
  run_npm "lint" lint
  run_npm "unit tests" test
fi

if [ "$MODE" = "full" ]; then
  run_npm "build" build
  run_npm "build library" build:lib
  run_npm "build server" build:server
  check_artifacts
  run_npm "end-to-end (browsers, hot-seat and online)" test:e2e
  if [ -n "${DIPLOMACY_ADJUDICATOR_URL:-}" ]; then
    run_npm "live scenarios" test:live
  else
    record "live scenarios" SKIP "DIPLOMACY_ADJUDICATOR_URL not set"
  fi

  mkdir -p .verify
  {
    echo '{'
    echo "  \"mode\": \"$MODE\","
    echo "  \"duration_ms\": $(( $(now_ms) - started )),"
    echo "  \"pass\": $pass, \"fail\": $fail, \"skip\": $skip,"
    echo '  "checks": ['
    n=${#results[@]}; i=0
    for r in "${results[@]}"; do
      i=$((i+1))
      IFS='|' read -r rn rs rd <<< "$r"
      sep=","; [ "$i" -eq "$n" ] && sep=""
      printf '    {"name": "%s", "status": "%s", "detail": "%s"}%s\n' \
        "$(json_escape "$rn")" "$rs" "$(json_escape "$rd")" "$sep"
    done
    echo '  ]'
    echo '}'
  } > .verify/report.json
fi

echo "----"
echo "passed: $pass  failed: $fail  skipped: $skip"
[ "$skip" -gt 0 ] && echo "note: skipped checks did not run. A skip is not a pass."
[ "$fail" -eq 0 ]
