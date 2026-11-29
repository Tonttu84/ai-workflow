# Handoff: run the workflow benchmark's pilot locally

For a Claude Code session on the owner's own machine (Linux, or WSL 2 on Windows). A cloud session built everything here, but could not run it: its sandbox forbids what EvoClaw's containers need (raised file limits, network control, internet inside containers). Your job is to run it, fix what breaks, and bring back the numbers.

## Read first

1. `rules/working-agreements.md`: the house rules, which bind you.
2. `docs/benchmark-plan.md`: the plan, fixed before the first run. The hypothesis, the claim's wording, the two arms, the simulated owner and what is counted are settled; changing any of them is a new decision row, and the owner's word for anything beyond a bug fix.
3. `benchmark/README.md`: the files and the commands.
4. Decision rows D186–D191 at the end of `docs/decisions.md`: why it is shaped this way.

## Where things stand

The branch is `claude/keen-gates-hvajjk`. Ask the owner whether it has merged before you branch.

| Part | State |
| --- | --- |
| Pilot milestones pinned (D191): `milestone_seed_5f5da48_1_sub-01`, `milestone_seed_5f5da48_1_sub-02`, `milestone_seed_a6e0be3_1_sub-01` | done |
| `owner_loop.py`, `count.py` | unit tested with stand-ins (`make test` runs `tests/benchmark.test.sh`) |
| Workflow arm setup in a container (`setup_workflow_arm`) | checked in a real milestone container: rules, 5 skills, `AGENTS.md`, the commit hook |
| `MilestoneRunner` accepts `run_build.py`'s arguments; the wrapper passes through what it does not override | checked |
| `Dockerfile.tools` build | **never run** |
| `check_grader.py`, EvoClaw's grader | **never run**: the cloud sandbox had no internet inside containers |
| A whole build, including the simulated owner in a real session | **never run** |

## What to do, in order

Stop and report to the owner at the first step that fails in a way you cannot fix as a plain bug. Do not change the plan to make a step pass.

1. **Setup** (`benchmark/README.md`, "Setup, once"): Docker, Python 3.10+, Claude Code logged in with the owner's Pro subscription, EvoClaw cloned to `~/EvoClaw` with its venv, the data at tag `v1.0.2`, `docker login`, then pull ripgrep's `base`, `base-offline` and the three pilot images (and `milestone_seed_2924d0c_1` for step 4).
2. **Tests**: `make test lint`. In the cloud session `tests/pre-push.test.sh` failed 2 of 257 tests, both about killing a gate's process group, and failed the same way on the commit before the benchmark work, so it looked environmental. Say whether it fails here.
3. **The grader**: `check_grader.py` on each of the three pilot milestones. Each must print `grader check: PASSED`. If one fails, read its `grader-check/<milestone>/*.json` and the evaluator's output. A failure is either our wrapper's bug, which you fix, or a problem with the milestone, which goes to the owner with the evidence.
4. **A trial build**: `run_build.py --milestone milestone_seed_2924d0c_1 --arm workflow --rep 0 --out ~/benchmark-runs/trial`. Note `/status` in Claude Code before and after: the share of the Pro window one build uses decides how the pilot is spread over days. Then read `conversation.jsonl` by hand:
   - Does the owner open in its own words, without pasting the spec?
   - Does it answer only what was asked, and never name code or a fix?
   - Does it end with `DONE` or `STUCK`?
   - Did the workflow agent find its rules (`~/.claude/CLAUDE.md`, the skills, `AGENTS.md`)?

   Also check that `exchange.json` has counts and that `evoclaw/evaluation/evaluation_result.json` exists and is not `infra_invalid`.
5. **The pilot**: six builds, each pilot milestone once per arm, alternating which arm goes first. Spread them over the Pro windows the trial suggests. Then `python3 benchmark/count.py ~/benchmark-runs`.
6. **Report** to the owner: the table, the per-arm totals, the cost of one build, anything that broke and how you fixed it. Fill in the claim of `docs/benchmark-plan.md` with the counts, whatever they show (D187). Do not decide the next stage: D189 leaves it to the owner (more repeats, more milestones, or stopping).

## Known risks to watch

- **EvoClaw's runner may retry or remind**: if the agent does not tag, it sends a commit reminder through `resume_session`. Our wrapper tags after the owner's verdict, so it should not, but a second `run()` call returns failure on purpose rather than holding a second conversation.
- **The agent's model alias**: `--model opus` passes through EvoClaw's `resolve_model_alias` unchanged to `claude --model`. If the CLI in the container rejects it, use a full model ID and record it.
- **Credentials**: EvoClaw copies `~/.claude/.credentials.json` into the container. The simulated owner gets a copy in its own empty config directory. If the login lives elsewhere (macOS Keychain), use WSL or Linux, or set `CLAUDE_CODE_OAUTH_TOKEN` from `claude setup-token`.
- **CPUs**: `run_build.py` and `check_grader.py` set EvoClaw's `docker_cpus` to the core count minus one, in a copy of the data under `<out>/workspace/`.
- **Tools image**: `Dockerfile.tools` runs `rustup component add` and `cargo install cargo-mutants@27.1.0` at build time, then copies `/opt/vendor` and `/usr/local/cargo/config.toml` from `base-offline`. If `cargo-mutants` fails to build, report it before dropping it: the workflow's hardening step uses it.
- **Contamination**: ripgrep's tests are public, and both arms share that. If the bare arm passes nearly everything, say so: it is a sign the tasks are too familiar.

## Rules for this work

- Commit only fixes to `benchmark/` and its tests, as Conventional Commits, on a branch. A change to the plan or to the owner prompt is a decision row first.
- Never commit the build outputs (`~/benchmark-runs`) or anything with credentials.
- The repository is public: keep reports generic.
- A build that was graded `infra_invalid` is reported as not graded, never left out or rerun quietly. A rerun gets a new `--rep` and is reported as one.
