# Workflow benchmark: pilot plan

The plan for idea 12 in `docs/ideas.md`, fixed before the first run (D187). It compares a bare coding agent with the same agent under this workflow, on real feature work in an existing codebase, driven by a simulated owner (D188), in stages (D189). Changing anything here after a run has started is a new decision row, and the plan's first version stays in git history.

## The hypothesis and the claim

- Hypothesis: on features built on top of an existing codebase, the workflow arm passes more of the project's own hidden tests and breaks fewer of its existing ones than the bare arm, for no more messages from the simulated owner.
- The claim the results may support, filled in with counts whatever they show (D96): "On <n> milestones of a real Rust project's release (EvoClaw, ripgrep 14.1.1→15.0.0), each built <k> times per setup with the same simulated owner, the workflow passed <a> of <A> hidden maintainer tests against <b> of <B> for the bare agent, broke <c> existing tests against <d>, and needed <m> owner messages against <n>. Tokens: <x> against <y>."
- A null or negative result is reported in the same form.

## The task set

- EvoClaw (https://github.com/Hydrapse/EvoClaw, MIT), ripgrep 14.1.1→15.0.0: a real release replayed as a chain of milestones, each with a written spec (`SRS.md`) and graded in a separate container by the tests the real change added (fail-to-pass) and the existing tests that must keep passing (pass-to-pass). The agent's own test files are not graded. `docs/research/benchmark-task-sets.md` has the evidence.
- The pilot milestones (data and images at EvoClaw v1.0.2), with their hidden tests (fail-to-pass plus none-to-pass); each also has about 1,100 existing tests that must keep passing:
  - `milestone_seed_5f5da48_1_sub-01`, nested alternates in glob patterns: 9 hidden.
  - `milestone_seed_5f5da48_1_sub-02`, a toggle for unclosed character classes in globs, built on sub-01: 10 hidden.
  - `milestone_seed_a6e0be3_1_sub-01`, moving the max-matches limit from the printer to the searcher: 8 hidden.
- Each build starts from the milestone's real starting code, with future git history removed and the graded tests hidden (EvoClaw's single-milestone mode), not from the agent's own earlier work: so the only difference between two builds of a milestone is the arm, and sub-02 still builds on sub-01's real code (D191).
- Docker is accepted on the owner's machine (D190).

## The two arms

Both arms use the same Claude Code version (pinned and recorded), the same model and effort, and the same container image: the milestone image plus vendored crates, clippy, rustfmt and cargo-mutants (`benchmark/Dockerfile.tools`). Each build's agent runs in a fresh container whose Claude Code config holds only the login, so the owner's own settings, hooks, plugins and MCP servers are in neither arm.

- Bare: no `CLAUDE.md`, no skills, no hooks.
- Workflow: this repository's rules imported as the user `CLAUDE.md`, its skills installed, its hooks installed in the project, and a project `AGENTS.md` for ripgrep from `templates/AGENTS.md`, written once before the pilot and the same for every build.

## The simulated owner

A Claude session in a fresh context per build, with no tools, the same prompt (`benchmark/owner-prompt.md`) and model in both arms, specified as `docs/research/human-effort-measures.md` describes:

- It holds the milestone's `SRS.md` as its full knowledge, and opens with a request in its own words, not the whole spec.
- It answers only what the agent asks, from the spec; otherwise "I don't know". It reveals details gradually, never writes code and never names a fix.
- It answers an approval request (a walkthrough, a skip) from the spec alone: approve when the agent shows the spec's examples behaving as written, otherwise say what differs.
- It ends with `DONE` when it would accept the work, or `STUCK` when the spec runs out; at most 10 messages per milestone.
- Its `DONE` passes nothing (D60): EvoClaw's grader decides.

## What is counted

Quality, decided by scripts:

1. Hidden tests passed (EvoClaw's fail-to-pass and none-to-pass), per milestone.
2. Existing pass-to-pass tests broken (failed or missing), per milestone.
3. `cargo clippy` warnings added by the change, counted in the agent's container before the agent starts and after the owner is done.

Human work: the simulated owner's messages and words, approvals included, per milestone (D188).

Beside them, not as the target (D187): tokens, wall-clock time, and the share of the subscription's five-hour window used, read from `/status` before and after.

Counted per milestone and per build, reported as counts, with every milestone named.

## Work before the first run

Built in `benchmark/` (its README has the commands):

1. Done: the milestone IDs above, from EvoClaw's data.
2. Done: `run_build.py` wraps EvoClaw's single-milestone runner, sends the simulated owner's turns through its `--resume` command and sets up the workflow arm in the container. The workflow arm's setup was checked in a real milestone container.
3. Done: the simulated owner's prompt and the counting script, the loop and the counting tested with stand-ins.
4. On the owner's machine, before the pilot: `check_grader.py` on each pilot milestone (ripgrep's real change passes every hidden test; the old code does not), then one trial build on a milestone outside the pilot, read by hand.
5. Each build keeps its conversation, counts and EvoClaw's output in its own directory as soon as it ends: the transcript format is internal and transcripts age out after 30 days.

## The pilot and what follows

- One build per arm on each of the 3 milestones: 6 builds.
- Then the owner looks at the results and decides (D189): more repeats of the same design, more milestones, or stopping. A larger run adds repeats, not a new variable (D188).
