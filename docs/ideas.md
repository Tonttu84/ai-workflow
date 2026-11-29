# Ideas

Improvements to the workflow left for later on purpose. Each entry says where it came from, why it waits and what would make it worth revisiting. An idea that is taken up becomes a decision row in `docs/decisions.md` and keeps its entry here, marked with that row's ID; one that is dropped keeps its entry too, marked with the reason. This file is public: keep entries generic, with no project names, private paths or accounts.

## 1. Formal verification

- Date: 2026-11-17
- Source: https://www.anthropic.com/research/formal-verification (Anthropic's Frontier Red Team with Theorem, 2026-10-22). Claude proved that 239 fuzz-test entry points across 123 open-source libraries from OSS-Fuzz never crash on any input under 64 MB, in Rocq, turning each existing fuzz test into a specification; it also built a Python interpreter in Rust and proved it against a published CPython semantics with Verus. Owner (idea, 2026-11-17): "This would be ideal way to do AI software but Im a bit skeptical if we can add this now".
- What: prove properties of a project's critical code instead of only testing them, with the specifications drawn from what the workflow already writes down.
- Why not now: the cost is at an organisation's scale (a proof can take hundreds of millions of tokens); the work rested on a prebuilt RISC-V and Linux machine model; and the post itself says "formally verified" is not "bug-free": a proof is only as good as its specification and its machine model.
- Revisit when: a Rust project has a small, critical core that Verus could cover, or proof costs drop. A first step that needs no prover: turn the locked tests and the feature files' Expected outcomes into written specifications.

## 2. The metrics script

- Date: 2026-11-17
- Source: D96 (the records stay machine-parseable; a metrics script comes later).
- What: a script that counts the decision rows, the escapes and the planted-bug review results across projects and reports them as counts.
- Why not now: the records are too few to say anything yet, and a script written before the first real numbers would guess at the questions.
- Revisit when: a few projects have kept the records for some weeks, or the owner asks a question the records could answer.

## 3. A per-test baseline in check-test-count

- Date: 2026-11-17
- Source: `scripts/check-test-count.sh`, which compares one number per report.
- What: keep the names of the tests each report ran, so that a deleted test is seen even when a new test in the same report keeps the count the same.
- Why not now: the count already catches a test lost on its own, and the locked tests are guarded by `check-locked-tests.sh`; a name list needs a committed baseline that changes with every renamed test.
- Revisit when: an escape shows a test swapped for another in the same change, or a renaming churn is cheap to record.

## 4. A check that a feature file's Rev matches its OpenFastTrace revision

- Date: 2026-11-17
- Source: `templates/openfasttrace.md` ("Nothing checks yet that the table's Rev and the OFT revision agree").
- What: a script that fails when an item's Rev in the feature table and the revision of its `feat~<id>~<rev>` ID differ.
- Why not now: OpenFastTrace runs in one showcase project only (D117), which has not started; until then review compares them.
- Revisit when: that project starts, or a mismatch gets past a review.

## 5. Per-testcase red-green from JUnit output

- Date: 2026-11-17
- Source: `scripts/check-red-green.sh`, which runs each locked test file as a whole.
- What: read the JUnit report of each run, so that every locked testcase, not only every file, must fail before the feature and pass after it; a vacuous test next to a real one in the same file would then be caught.
- Why not now: it needs each stack's runner to write a report for a single-file run, and the hardening step's mutation run already finds tests that check nothing.
- Revisit when: an escape shows a vacuous locked test that shared a file with a real one.

## 6. Research: simpler languages for agent work

- Date: 2026-11-17
- Source: one practitioner's report of agents struggling to write and fix Rust tests.
- What: research whether a simpler language such as Go suits agent-written services better than Rust (the stack proposal's compiled default), by how often agents get code and tests right and how fast the loop is.
- Why not now: one report is an anecdote, and no project is waiting on the choice.
- Revisit when: the next compiled-language project is planned, or the escapes log shows agents repeatedly failing on one language.

## 7. Tamper-resistant records for tier 2

- Date: 2026-11-17
- Source: D59 and D99 (tier 2 audit evidence; tamper-resistant records are not yet defined).
- What: records of what was checked (gate runs, reviews, walkthroughs) that an agent or a later edit cannot quietly change, such as signed commits or CI attestations.
- Why not now: tier 1 guards against forgetting and a false "done", not against tampering, and no showcase project needs audit evidence yet.
- Revisit when: a showcase project is meant to show audit evidence to someone outside, or a record is found changed after the fact.

## 8. A CI workflow template for the gate and the deferred mutation run

- Date: 2026-11-17
- Source: D100, confirmed by the owner in D116; the second docs review (no CI template runs `check-features.sh`); D129, whose required CI job in a showcase project with feature files is the gate half of this idea.
- What: a workflow template that runs `.ai-workflow/check-features.sh --base origin/main` with full history, and the scheduled diff-scoped mutation run of D75.
- Taken up, the gate half: D137 (2026-11-18), as `templates/feature-check.yml`. The mutation half still waits.
- Why not now: for the mutation half, a mutation run depends on the stack, and private repositories' Actions minutes are scarce (D39); a template written before a project needs it would be a guess.
- Revisit when: the first project with feature files sets up its CI (recheck 2027-02-16); that project writes the mutation workflow and it becomes the template. The first candidate is the first showcase project with feature files, which sets up the gate's CI job at setup (D129).

## 9. A file-length limit

- Date: 2026-11-23
- Source: a hackathon organiser's engineering rules (D182): no hand-written source file over 600 lines, checked by a script in the gate, with generated code, migrations and tests left out.
- What: a limit on the length of a hand-written source file, beside the function limits of `templates/function-limits.md`, so that a file is split by responsibility before it is too long to review.
- Why not now: the function limits are still a first guess that no project has measured, and a file limit needs a check for each stack: a linter rule where one exists, a script of ours elsewhere. Which linters have one is not checked.
- Revisit when: a review or a walkthrough stalls on a file too long to read, or the function limits have been measured on real projects and made errors.

## 10. A coverage floor on logic

- Date: 2026-11-23
- Source: the same rules (D182): at least 60 % of lines, functions, branches and statements covered in the logic folders, with UI pages not counted. `docs/research/test-strength.md` (option C) rates changed-line coverage as cheap and gateable, but as finding code no test reaches, not weak assertions.
- What: a coverage floor in the gate, on a project's logic folders or on the changed lines, so that code no test reaches is seen.
- Why not now: new logic is written test first, and the hardening step's mutation run on the changed lines checks the same code more strictly (D75, D76). A floor would mostly measure old code, and a number invites tests written to reach it.
- Revisit when: a migrated project has old logic that no test reaches, or an escape shows untested code that got past the review and the hardening.

## 11. A secret scan in this repository

- Date: 2026-11-23
- Source: D180, which gives every project a secret scan and leaves this repository without one.
- What: the same scan here: a `pre-commit` hook over the staged files and a scan of the tracked files in `make test lint`.
- Why not now: this repository holds rules, templates and scripts, with no credentials and no `.env`, and a scanner would be its first dependency beyond bash, git and ShellCheck. Which scanner suits a repository without a package manager (a single binary) is not researched.
- Revisit when: a scanner is chosen for the first project without Node.js, or a secret is found in this repository's history.

## 12. Benchmarking the workflow

- Date: 2026-11-28
- Source: Owner (idea, 2026-11-28): "todo benchmarking the workflow somehow". Related to idea 2 (the metrics script) and D96, which count what the records already hold; this one would measure the workflow against something.
- Budget: Owner (instruction, 2026-11-29): "I want something not huge, I have my pro, not endless tokens of some AI company. The max is spending a few days to benchmark, not a month of tokens". A benchmark fits a few days of runs on one consumer subscription; anything that needs a lab's scale of runs is out.
- Goal: D187, Owner (preference, 2026-11-29): "the metric Im mostly interested is prompting and other human work vs quality". The result is meant for the owner's CV. Tokens are recorded but are not the target, and the budget may stretch somewhat past a few days if nothing smaller answers the question.
- Budget, later: Owner (preference, 2026-11-29): "normal token usage isnt really a limit, the pro has plenty for casual use"; the runs happen at weekends or beside the owner's own projects. A larger run on an employer's tokens is possible if this one proves fruitful and can be pitched: "this is kind of thing to note, not the main plan".
- A simulated owner: Owner (idea, 2026-11-29): "One option to have an agent do the prompting to kind of keep the playing field neutral. I will learn from the first pass but the agent can be cleared". An agent in a fresh context plays the owner from a fixed spec, so the second setup does not gain from what the first taught; its prompts are the human work counted.
- Tasks: Owner (instruction, 2026-11-29): "I dont want generic agent benchmarks as problem sets, this isnt about optimizing the AI this is about optimizing the workflow to match a realistic real software project where you build on top of other stuff". The tasks are features added to an existing codebase, each building on the last, not puzzles, single bug fixes or model-ranking sets.
- Several sets: Owner (preference, 2026-11-29): "it would also be useful to see where it helps and where it does not and does it match the assumption that it would work best in a realistic project where you add features on top of existing repo or fix existing issues etc". Realistic feature and issue-fix work stays the main set; a generic set may run beside it as a contrast, to test that hypothesis. The hypothesis is written down before the runs (D187). The order is set by D189: the most realistic set first, a few pilot tries, then the owner decides.
- What: a way to tell whether the workflow's rules pay for their cost: for example, the same small tasks run with these rules and with a bare setup, compared on what got past (escapes, planted bugs missed, tests that check nothing) and on tokens and time; or a rule switched off for a while to see what it was catching.
- Why not now: nothing is designed yet, and the "somehow" is the open question. Agent runs are costly and vary from run to run, so a fair comparison needs repeated runs of the same tasks with a deterministic check of each outcome (D60), and the records it would be judged by are still few (D96).
- Research: `docs/research/workflow-benchmarking.md` (2026-11-29), with the budget recorded as D186. Its first pick, as inference: a planted-bug review comparison of about 40–60 short runs, then a paired run of 8 small tasks only if that shows a difference. It weighed tokens, before D187 made human work the measure. A second report, `docs/research/human-effort-measures.md` (2026-11-29), covers counting human work from transcripts and specifying a simulated owner; its pick, as inference, is the simulated owner for the headline numbers and a few builds by the owner as a check. The owner chose the simulated owner alone (D188). A third report, `docs/research/benchmark-task-sets.md` (2026-11-29), picks the task set; its first pick, as inference, is EvoClaw's ripgrep release range (Rust), whose milestones build on one another, with FeatBench as the fallback. The owner took it (D190), and `docs/benchmark-plan.md` holds the pilot plan.
- Revisit when: the metrics script (idea 2) is written, or the owner wants to know whether a rule is worth keeping, or a set of small tasks with known correct outcomes exists to run against.
