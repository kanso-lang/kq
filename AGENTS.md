# AGENTS.md: kq

kq is a jq written in kanso. `README.md` says what it does and how fast.

How the work is run (the tracker, merging, the writing voice, a failing spec
before every fix) is written once, in kanso's `AGENTS.md` and `.agents/rules/`.
Those rules hold here too: clone https://github.com/kanso-lang/kanso and read
them. What is unfinished across the repositories is in kanso's
`design/handoff.md`, while that file exists.

## Building and testing

`.kanso-version` names the kanso commit this repository builds with. Build that
compiler in a checkout of its own:

```
git clone https://github.com/kanso-lang/kanso ~/kanso-pinned
(cd ~/kanso-pinned && git checkout "$(cat "$OLDPWD/.kanso-version")" && cargo build --release)
```

`KANSO=~/kanso-pinned/target/release/kanso sh spec.sh` runs the specs. With jq
installed it also compares kq with jq, byte for byte. CI builds with clang 19, so
take instruction counts from CI.

## Rules

- **The files under `bench/` hold what the pinned compiler measures.** When
  `.kanso-version` moves they may move with it. Regenerate them in the same pull
  request, and say which way each went.
- **A bug in the compiler is fixed in kanso.** Move the pin once the fix is on
  kanso's main.
