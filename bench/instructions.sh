#!/bin/sh
# The dimension none of kq's other veins can see.
#
# Bumping the pin fourteen commits on 2026-08-14 moved the headline row from
# 147 ms to 39.8 ms — a 3.7x change in the number the README publishes — and
# every deterministic gate in this repo stayed green without regeneration.
# Both cost goldens passed, the scale gate passed, and bench/numbers_gate,
# whose entire job is to notice that the published numbers no longer describe
# the compiler in the tree, passed too.
#
# That is because both quadratics were invisible to an allocator counter: one
# was a survival check that allocates nothing, the other a copy into a buffer
# that already existed. The gate answers "were the allocations the same" and
# gets read as "do the published numbers still hold". Here those came apart in
# the favourable direction; nothing stopped the next one going the other way.
#
# Callgrind counts rather than samples, so three runs give the same digits and
# no other process on the box can reach it. The environment is emptied because
# the kernel copies it onto the new process's stack and libc walks it before
# main, so a run id that gained a digit reads as work nobody wrote.
set -e
: "${KQ:=./kq}"

# Whose numbers these are. The first line of the golden says these rows are
# counted on the linux runner, and until this existed nothing checked it —
# kanso learned on 2026-08-23 that two ubuntu 24.04 boxes one glibc revision
# apart read a vein like this one hundreds of instructions apart, which is
# larger than most of what it exists to catch. Anywhere but the host named in
# the golden, this refuses before spending a minute measuring, and prints no
# numbers at all: a diff is what invites somebody to paste it.
#
# glibc alone, not valgrind: callgrind's version moves every row at once the
# way any toolchain bump does, and pinning it here would make this unanswerable
# on a box with no valgrind to ask.
glibc=$(ldd --version 2>/dev/null | head -1 | sed -n 's/.*GLIBC \([^)]*\)).*/\1/p')
if [ -z "$glibc" ]; then
  glibc=$(ldd --version 2>/dev/null | head -1 | awk '{print $NF}')
fi
have="glibc=${glibc:-unknown}"
want=$(sed -n 's/^# measured-on //p' bench/instructions_golden.txt)
echo "instructions vein: measured-on $want; here $have"

# Two hosts can fail that check and they do not deserve the same answer, which
# this refusal did not distinguish until the runner image moved out from under
# it on 2026-09-12.
#
# A CONTAINER may not measure. Its numbers going into the golden over the
# runner's is the exact accident the refusal was written after, so it prints
# nothing and there is nothing to paste.
#
# CI may measure, because CI's sitting is the only one that may ever be
# recorded. It measures, prints, and STILL FAILS: nothing is compared.
#
# Without that second case the instruction above — "let CI measure it and copy
# the rows out of the job log" — is unfollowable the moment CI itself is the
# mismatching host. The runner went glibc 2.39-0ubuntu8.8 -> 8.9 and the gate
# refused on the only box allowed to answer it, telling a reader to go and
# read rows that were never produced. kanso hit this on 2026-09-03 when the
# runner's rustc moved under all three of its compile veins, and the shape
# here is its scripts/gates/host_gate.sh, which draws the line the same way and
# for the same reason.
cannot_compare=
if [ "$want" != "$have" ]; then
  echo "::error::these rows were measured on $want and this host is $have,"
  echo "::error::so the two cannot be compared. Do not regenerate"
  echo "::error::bench/instructions_golden.txt from here — let CI measure it"
  echo "::error::and copy the rows out of the job log. If the runner image"
  echo "::error::itself moved, every row moves with it and none has"
  echo "::error::regressed: regenerate all four in one go, update the"
  echo "::error::measured-on line, and say so in the pull request."
  if [ -z "$GITHUB_ACTIONS" ]; then
    exit 1
  fi
  echo "::error::Measuring anyway, because this is CI and CI's sitting is the"
  echo "::error::only one that may ever be recorded. The rows below are this"
  echo "::error::runner's, on a host the golden does not name. NOTHING IS"
  echo "::error::COMPARED and this gate still fails."
  cannot_compare=1
fi

# The CPU is printed on every run, so a reader sees which silicon counted the
# rows. It does not change them: the normalization below makes four runners on
# three CPUs read identical rows (kq#250).
loader=/lib/x86_64-linux-gnu/ld-linux-x86-64.so.2
if [ -x "$loader" ]; then
  features=$("$loader" --list-diagnostics 2>/dev/null || true)
  fam=$(printf '%s\n' "$features" | sed -n 's/^x86.cpu_features.basic.family=//p')
  mod=$(printf '%s\n' "$features" | sed -n 's/^x86.cpu_features.basic.model=//p')
  echo "instructions vein: this cpu is family $fam model $mod"
fi

# The 1.9 MB fixture is ten flat copies of what the repo already carries, the
# same one bench/kq_race.sh builds. It is the row the two quadratics lived in,
# so a vein that skipped it would miss the thing it exists for.
python3 -c "
import json
d = json.load(open('bench/large.json'))
json.dump(d * 10, open('/tmp/kq_big.json', 'w'), separators=(',', ':'))
"

# THE SILICON IS NORMALIZED, the way kanso's own instruction gates do it, with
# kanso's own files from the checkout KANSO was built in. Before this the rows
# moved with the CPU the job landed on: at one kanso pin a run on Intel read
# print_small 798 above the AMD sitting, so a gate whose job is to catch a
# change in kq's work kept failing on the runner's silicon and asking for
# re-runs until one landed on the recorded CPU. glibc picks its string
# routines and its malloc and copy thresholds from what the CPU reports, so
# the tunables pin the thresholds (scripts/gates/tunables.sh) and memcmp,
# bcmp, memcpy and memmove are replaced for the counted run by ones whose cost
# does not depend on where the operands sit (scripts/gates/address_blind.sh,
# which proves the replacement before printing its path).
kanso_tree=${KANSO_TREE:-$(cd "$(dirname "${KANSO:-kanso}")/../.." && pwd)}
[ -f "$kanso_tree/scripts/gates/tunables.sh" ] || {
  echo "::error::no kanso checkout at $kanso_tree to normalize the silicon with;"
  echo "::error::set KANSO_TREE to the kanso tree KANSO was built in"
  exit 1
}
. "$kanso_tree/scripts/gates/tunables.sh"
# The preload cannot reach the copies glibc makes for itself, in realloc and
# stdio, and those pick an AVX-512 or ERMS variant where the CPU offers one.
# Masking those features down to what every runner has gives every runner the
# same variants.
tune="$tune:glibc.cpu.hwcaps=-AVX512F,-AVX512VL,-AVX512BW,-AVX512DQ,-AVX512CD,-ERMS,-FSRM"
blind=$(cd "$kanso_tree" && sh scripts/gates/address_blind.sh)

for row in ".:bench/large.json:print_small" \
           ".:/tmp/kq_big.json:print_big" \
           ".[0].k0_30:bench/large.json:path_small" \
           ".[0].k0_30:/tmp/kq_big.json:path_big"; do
  q=${row%%:*}; rest=${row#*:}; f=${rest%%:*}; name=${rest#*:}
  # Counted from libc's entry, past the dynamic loader. Before main the loader
  # searches /etc/ld.so.cache, whose cost is the runner image's: two builds of
  # one ubuntu-24.04 image put every row here 130 apart on 2026-11-18, all of
  # it in _dl_cache_libcmp and _dl_load_cache_lookup (kanso's
  # scripts/gates/past_the_loader.sh has the measurement).
  env -i PATH=/usr/bin:/bin GLIBC_TUNABLES="$tune" LD_PRELOAD="$blind" \
    valgrind --tool=callgrind --toggle-collect='__libc_start_main*' \
    --callgrind-out-file=/tmp/cg.$name "$KQ" "$q" "$f" \
    >/dev/null 2>/tmp/ir.$name
  printf '%s %s\n' "$name" "$(grep -o 'I   refs:.*' /tmp/ir.$name | tr -dc 0-9)"
done > work.txt

if [ -n "$cannot_compare" ]; then
  echo "=== every row as measured on $have, to copy into the golden"
  cat work.txt
  echo "::error::These four rows are this runner's and the golden's are"
  echo "::error::$want's. They are not a diff and no row here has been"
  echo "::error::compared to anything. If the runner image moved, every row"
  echo "::error::moved with it and none has regressed: take all four in one"
  echo "::error::go, update the measured-on line, and say so in the PR."
  exit 1
fi

if [ ! -f bench/instructions_golden.txt ]; then
  echo "no golden yet — these are the numbers to commit:"
  cat work.txt
  exit 1
fi

# A row in the golden is a name and a count. Everything else in the file is
# prose, and prose is a `#` line OR a BLANK one — which this reader did not
# know until 2026-09-14. kq#105 wrote a history note separated from the one
# above it by an empty line instead of a bare `#`, `grep -v` kept it, and
# work_want.txt came out five lines against work.txt's four. The gate failed
# with all four rows byte-identical to what this runner had just measured,
# under a message reading "the work kq does changed" — which was false, and
# cost a round to disbelieve. A gate that can say that about an unchanged
# binary is worse than the typo it caught.
#
# The blank is dropped rather than forbidden: a separator between two notes is
# ordinary, and a vein whose header cannot hold one is a trap laid for the next
# person to write in it.
golden_rows() {
  grep -v '^#' bench/instructions_golden.txt | grep -v '^[[:space:]]*$'
}
golden_rows > work_want.txt
if diff work_want.txt work.txt; then
  echo "instructions: every row is where it was"
else
  # The rows again, whole, at the tail of the log, which is the part the log
  # API reliably hands back. A session bumping the
  # pin from a container cannot measure these rows itself — that is the whole
  # point of the measured-on refusal above — so this print is how the numbers
  # travel from the runner into the golden.
  echo "=== every row as measured here, to copy into the golden"
  cat work.txt
  echo "::error::the work kq does changed. A rise is a regression to explain"
  echo "::error::and a fall is a win to bank — say which in the PR and"
  echo "::error::regenerate"
  echo "::error::bench/instructions_golden.txt. This is the vein that would"
  echo "::error::have caught the two quadratics whose fix took the 1.9 MB"
  echo "::error::print from 147 ms to 39.8 ms while every allocator counter"
  echo "::error::in this repo held still."
  exit 1
fi
