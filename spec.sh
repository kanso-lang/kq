#!/bin/sh
# kq's spec suite: unit tests, then fixture goldens, then (when jq is
# present) byte-identity against jq -S on every fixture x query. CI gates
# on all three. KANSO points at the compiler binary.
#
# KQ_STORED=report downgrades the checks that compare against a FILE — the
# cost goldens and the published-numbers stamp — from gating to reporting.
# Nothing else changes, and the default is unchanged.
#
# The split is by what a check compares itself to, not by what it measures.
# Unit tests, the fixture goldens and the scale gate all compute their
# reference inside the same run, so they cannot be stale and stay gating
# wherever they run. The cost goldens and the stamp compare against values
# committed here, which are only true for the compiler this repo pins.
#
# That matters upstream. kanso's CI runs this suite against the compiler on
# its pull request, and between a kanso merge and the pin bump here the two
# disagree — so every unrelated kanso PR opened in that window failed on a
# stored number that had nothing to do with it. Correctness is what kanso
# needs to gate on; these numbers are this repo's to judge, at the moment it
# chooses to absorb a compiler.
set -e
KANSO=${KANSO:-kanso}
STORED=${KQ_STORED:-gate}

# jq is this suite's ORACLE, the way the interpreter is kanso's. Without it the
# fixture goldens still run, and they only say kq agrees with what kq printed
# when the golden was written; the claim on the README — byte-identical to
# `jq -S` — is the half that needs jq present to mean anything.
#
# That half used to be `if command -v jq`, and on a box without jq every case
# printed `ok:` and the suite ended "all green" having compared nothing against
# the oracle. A green suite that proves nothing is worse than a red one,
# because it stops anybody looking. kanso's ratchet ran this very suite on a
# box with no jq until 2026-09-03.
#
# So the absence is refused, and KQ_JQ=optional is the way to say you meant it
# — which then reports the count rather than claiming the comparison ran.
JQ=${KQ_JQ:-require}
compared=0
cases=0
if ! command -v jq >/dev/null && [ "$JQ" = require ]; then
  echo "jq is not installed, and it is this suite's oracle: the fixture"
  echo "goldens compare kq against kq, and only jq -S can say whether the"
  echo "README's byte-identity claim still holds. Install jq, or run with"
  echo "KQ_JQ=optional to say you accept a suite that does not check it."
  exit 1
fi


echo "== unit tests =="
"$KANSO" test query

echo "== build =="
# `--counters` because the cost-goldens step below reads the allocator
# counters out of THIS binary at run time, and since kanso#1396 a binary built
# without them says so and prints nothing rather than printing a block that is
# mostly right. The bytes kq writes are identical either way -- the gates only
# count -- so the fixture goldens above and the jq comparison are unaffected,
# and the wall-clock table was never taken from here.
"$KANSO" build "$(pwd)" --release --counters >/dev/null

run_case() {
  query=$1; fixture=$2; name=$3
  cases=$((cases + 1))
  actual=$(./kq "$query" "fixtures/$fixture.json")
  expected=$(cat "fixtures/expected/$name.out")
  if [ "$actual" != "$expected" ]; then
    echo "GOLDEN MISMATCH: $name ($query on $fixture)"; exit 1
  fi
  if command -v jq >/dev/null; then
    theirs=$(jq -S "$query" "fixtures/$fixture.json")
    if [ "$actual" != "$theirs" ]; then
      echo "JQ DIVERGENCE: $name ($query on $fixture)"; exit 1
    fi
    compared=$((compared + 1))
  fi
  echo "ok: $name"
}

run_case '.'                    unicode  unicode_identity
run_case '.mixed[3].deep_key'   unicode  unicode_path
run_case '.escapes'             unicode  unicode_escapes
run_case '.'                    numbers  numbers_identity
run_case '.big_int'             numbers  numbers_bigint
run_case '.floats[3]'           numbers  numbers_exponent
run_case '.'                    edge     edge_identity
run_case '.deep.a.b.c.d.e[1].f' edge     edge_deep_path
run_case '.empty_obj'           edge     edge_empty
run_case '.missing[2].key'      edge     edge_missing
run_case '.'                    nested   nested_identity
run_case '.[0].k0_30'           nested   nested_path

# What kq cannot do is a sentence on standard error and status 1.
refused() {
  status=0
  said=$(./kq "$1" "$2" 2>&1 >/dev/null) || status=$?
  if [ "$status $said" != "1 $3" ]; then
    echo "a refusal: wanted '1 $3', got '$status $said'"; exit 1
  fi
  echo "ok: $3"
}
refused . fixtures/absent.json 'kq: fixtures/absent.json is not there'
refused . fixtures 'kq: cannot read fixtures: it is a directory'
refused . spec.sh 'kq: unexpected character `#`, at byte 1'
refused '.a[' fixtures/edge.json 'kq: bad path: expected `]`, at byte 4'

# What actually ran, rather than a word that covers either case.
echo "kq specs: $cases fixture goldens, $compared of them compared against jq -S"

echo "== the instruction golden's rows are rows =="
# bench/instructions.sh splits its golden into prose and rows, and everything
# it does afterwards — the diff that decides whether kq's work changed — rests
# on that split being right. On 2026-09-14 it was not: a blank line separating
# two history notes survived the reader, work_want.txt came out one line longer
# than the measurement, and the gate reported "the work kq does changed" with
# all four rows byte-identical. The gate cannot catch this itself; by the time
# it speaks it has already spent a minute under callgrind and is comparing the
# wrong thing.
#
# So the split is checked here, where it costs nothing, and it is checked
# against the reader THE GATE ACTUALLY USES: golden_rows is lifted out of
# bench/instructions.sh by text and run. A copy of the expression would go
# green the moment the gate's own diverged, which is exactly when this needs
# to speak.
rows=$(sed -n '/^golden_rows() {$/,/^}$/p' bench/instructions.sh)
if [ -z "$rows" ]; then
  echo "bench/instructions.sh has no golden_rows() to lift. If the reader was"
  echo "renamed, rename it here too — this check must read the real one."
  exit 1
fi
eval "$rows"
bad=$(golden_rows | grep -vcE '^[a-z0-9_]+ [0-9]+$' || true)
count=$(golden_rows | wc -l | tr -d ' ')
if [ "$bad" != 0 ]; then
  echo "bench/instructions_golden.txt: $bad line(s) the gate will read as a row"
  echo "are not one. A row is a name and a count; prose is a '#' line. A blank"
  echo "line between two notes is the way this last happened."
  golden_rows | grep -nE -v '^[a-z0-9_]+ [0-9]+$'
  exit 1
fi
if [ "$count" != 4 ]; then
  echo "bench/instructions_golden.txt holds $count rows and the gate measures"
  echo "four (print_small, print_big, path_small, path_big). The diff would"
  echo "fail whatever the binary does."
  exit 1
fi
echo "ok: four rows, each a name and a count"

echo "== cost goldens (allocator counters, deterministic, diffed) =="
check_costs() {
  query=$1; golden=$2; fixture=$3
  KANSO_COUNTERS=1 ./kq "$query" "$fixture" >/dev/null 2>/tmp/kq_counters.txt
  grep -E "^[a-z0-9_]+=" /tmp/kq_counters.txt > /tmp/kq_counters_clean.txt
  if ! diff "$golden" /tmp/kq_counters_clean.txt; then
    echo "COST DRIFT: $golden — the allocator counters moved. A fall is a win"
    echo "to bank and a rise is a regression to explain; either way, say which"
    echo "in the PR and regenerate the golden there. This diff has no opinion"
    echo "about direction — the scale gate below is what refuses a regression."
    [ "$STORED" = report ] || exit 1
    echo "(reported, not gated: this golden belongs to the pinned compiler)"
    return 0
  fi
  echo "ok: $golden"
}
check_costs '.'           bench/cost_golden.txt         bench/large.json
check_costs '.[0].k0_30'  bench/cost_golden_decode.txt  bench/large.json
check_costs '.[0].name'   bench/cost_golden_escapes.txt bench/escapes.json

echo "== scale gate (every counter linear in the input) =="
"$KANSO" run bench/scale_gate

echo "== published numbers still describe this compiler =="
if [ "$STORED" = report ]; then
  "$KANSO" run bench/numbers_gate \
    || echo "(reported, not gated: the stamp belongs to the pinned compiler)"
else
  "$KANSO" run bench/numbers_gate
fi
