---
name: xray-next
description: Working on xray-next, the owner's modified Xray-core for a Netgear Nighthawk M1 router (single-core ARMv7, no AES, kernel 3.18) in xray-next/ of this repository. Use it for ANY change, review, measurement or question about that core or its switches, including reels or browsing stutter, ping during downloads, CPU use, zero copy (splice), prewarm, the ping governor, QUICKACK, BBR, the xlite panel's XrayEnv, or a request to check that the core has no defect, even when the user only says "the core" or "النواة". It holds the build, the team of engineer, reviewer, verifier and judge, the acceptance rules, every defect found so far, and the on-device check.
---

# xray-next

The owner runs this core on a phone-network router. A defect costs them stutter, a dead connection or a
crashed core on a device you cannot touch. Everything you measure here is a simulation; the router is the
final judge. Talk to the owner in plain Iraqi Arabic, short, with result tables where useful.

Read first: `xray-next/HANDOFF.md` (what exists, measurements, known limits, traps) and, for panel work,
`xray-next/UI-GUIDE.md`.

## Ground rules
- `1-xray-mod.patch` is the owner's work: never edit it, never drop one of its features (zero copy both ways,
  socks uplink splice, `XRAY_SPLICE_*` switches, `/tmp/xray-splice.stat`, `XRAY_CPUPROFILE`). Changes go into
  `2-warm.patch` (and `overlay/`).
- Build only with `xray-next/build.sh`; a plain `go build` misses the overlay. The sha in HANDOFF.md and
  UI-GUIDE.md must match the delivered `xray-next/xray`.
- Never claim "it can never stutter" or "no defects": say what was tested and what was not.
- A new switch needs a safe default, an off value, and a line in HANDOFF.md, README.md and UI-GUIDE.md.
- The repository is public: no addresses, ids or keys of the owner in it.

## The team
Changes to the core go through four roles. The orchestrator (the session talking to the owner) splits the
work into parts small enough to review in one sitting: one feature or one fix, with its tests.

| Role | Agent file | Gets | Gives |
|---|---|---|---|
| Engineer | `.claude/agents/xray-engineer.md` | one part card | the change in 2-warm.patch, unit tests, a short note |
| Reviewer | `.claude/agents/xray-reviewer.md` | the diff and `references/defects.md` only, never the engineer's reasoning | findings with file:line, or "no findings" |
| Verifier | `.claude/agents/xray-verifier.md` | the built core | `verify.sh` report, plus targeted tests the part needs |
| Judge | `.claude/agents/xray-judge.md` | the reports only, no code | accept / return (with the reason) / drop |

Conveyor: while the reviewer reads part 1, the engineer writes part 2; while the verifier measures part 1,
the reviewer reads part 2. Reading and unit tests may overlap; measuring steps never do, because they share
one CPU and parallel measuring was shown to distort the numbers.

A part returned twice is dropped and reported. Nothing reaches the owner before the judge accepts it.

### Part card (the orchestrator writes one per part, in the scratchpad)
```
part: <n> <title>
goal: what the owner gains, in one line
where: files likely touched
done when: the acceptance rules in references/acceptance.md, plus <part-specific measurement>
risks: which entries of references/defects.md it is near
state: engineer | review | verify | judge | accepted | returned(<reason>) | dropped
```

### Starting the agents
Spawn them with the Agent tool and these files as subagent types; in the prompt pass the card and the paths,
not your own conclusions (the reviewer especially must form its own view). Models: engineer the strongest
available, reviewer a different model from the engineer, verifier and judge a cheaper one. If a model id in an
agent file is refused, use the alias (opus, sonnet) and tell the owner.

## Tools (xray-next/tools)
- `devtree.sh <dir>`: working tree, HEAD = official + owner, 2-warm.patch staged. After a change:
  `git add -A && git diff --cached --binary > xray-next/2-warm.patch`.
- `verify.sh <step>`: build, unit, feat, pages, loss, soak, life; `quick` and `full`. One line per check
  in `$WORK/report.txt`. It compares with the owner's original and counts only what is worse than it.
- `known-races.txt`: races proven to come from official code. Add one only after reproducing it without
  2-warm.patch.
- `device-check.sh`: for the owner, on the router: `start`, `report`, `ping`. Ask for its report after a
  day on any new core; it is the only real evidence.
- `bench/` and `bench/vm/`: the simulators behind verify.sh, for part-specific tests (reels, held ACKs on an
  ARM 3.16 kernel, link changes). HANDOFF.md "Traps when testing" before using them.

## Delivering
1. Judge accepted every part. 2. `build.sh test`, sha into HANDOFF.md and UI-GUIDE.md, docs updated.
3. Commit and push on the session's branch. 4. Rebuild the handoff package
   (`tar czf <scratch>/xray-next-handoff.tar.gz --exclude=xray-next/xray xray-next`), build from an extracted
   copy, check the sha. 5. Send the core and the package. 6. Tell the owner: what changed, measured numbers
   (simulation), what was not tested, the off switch, and ask for `device-check.sh report`.

## References
- `references/acceptance.md`: the judge's rules. Read before judging or before claiming a gain.
- `references/defects.md`: every defect found so far and how it hid. The reviewer's checklist; read it
  before writing code near the same place.
- `references/measuring.md`: how to measure without fooling yourself.
