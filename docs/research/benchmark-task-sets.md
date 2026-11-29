# Research: existing task sets for benchmarking a coding workflow

Date: 2026-11-29 · Depth: normal
Volatility: fast
Question: Which existing, well-regarded task sets give realistic project work (features added on top of an existing repository, or fixes to its issues), each with a natural-language spec and hidden deterministic tests, that a solo developer could use to compare a bare coding agent against the same agent with a workflow, driven by a simulated owner, on one consumer subscription; and which tasks fit a first pilot?
Feeds: D188, D189 and the task choice for idea 12 in docs/ideas.md
Used: 16 searches, 17 sources (budget: about 20 and 15; sources went over). arxiv.org, huggingface.co, swebench.com and one blog host were refused, so paper figures are from search summaries; repositories were read by shallow `git clone`.

## Answer

Realistic sets come in three kinds: replays of single real feature PRs (FeatBench, Doc2Feat-bench (formerly NoCode-bench), FEA-Bench, SWE-Dev, FeatureBench), replays of a real release as a chain of dependent milestones (EvoClaw, also published as SWE-Milestone; SWE-EVO), and staged build-up projects (Web-Bench, CodeCrafters) (F1–F8). Only EvoClaw gives features that build on each other inside a real codebase with its own dependencies and tests. Its harness already drives Claude Code from a subscription login (F5). FeatBench has plain "I want…" specs on real repositories, but its tasks are independent and small (median 14 added lines) (F1). Inference: pilot on EvoClaw's ripgrep 14.1.1→15.0.0 itinerary (Rust), with FeatBench as the fallback if EvoClaw's data or Docker images cannot be fetched.

## Findings

1. FeatBench v1.0: 156 tasks from 25 Python repositories (56 from conan). The specs are LLM-written "I want…" requirements without code hints. Grading uses FAIL_TO_PASS and PASS_TO_PASS pytest lists in Docker. The median task adds 14 lines over 2 files (counted from `dataset/featbench_v1_0.json`). MIT. [HIGH] https://github.com/TsinghuaISE/FeatBench (8157fef, 2026-03-13)
2. Doc2Feat-bench (renamed NoCode-bench, ASE 2026): 634 tasks with a 114-task verified subset; documentation changes are the spec; Docker; MIT. [HIGH] https://github.com/NoCode-bench/NoCode-bench (145e260, 2026-08-01). FeatBench's authors say it and FEA-Bench give code hints (identifiers, signatures). [MEDIUM, summary] https://arxiv.org/abs/2509.22237. That is one readable source: the second was on a refused host.
3. FEA-Bench: 1,401 Python tasks from 83 repositories, an SWE-bench-style harness, a 200-task Lite list, MIT. [HIGH] https://github.com/microsoft/FEA-Bench (eb4062e, 2026-11-17)
4. FeatureBench runs Claude Code among its agents. Its best lite-split resolved rate is 46.7%, and its tasks are synthesized from test dependency graphs. [HIGH] https://github.com/LiberCoders/FeatureBench (08b25d9, 2026-10-30). SWE-Dev averages 190 changed lines per task. [MEDIUM, summary] https://arxiv.org/abs/2505.16975. Its repository has no licence file. https://github.com/DorothyDUUU/SWE-Dev (839148b)
5. EvoClaw v1.0.2 covers 7 real release ranges: ripgrep and nushell (Rust), navidrome and go-zero (Go), dubbo (Java), element-web (TypeScript) and scikit-learn (Python).
   - Each range is a dependency DAG of milestones, with an `SRS.md` spec for each.
   - The agent works in one persistent container and tags each milestone; a watcher grades the tag in a separate container (F2P, P2P).
   - It has adapters for Claude Code, Codex, Gemini CLI and OpenHands. The Claude Code runner reads a `claudeAiOauth` login. The adapter has no option for adding rules or skills.
   - Configs allow 18,000 s per repository. It needs Docker (about 115 images). MIT.
   - ripgrep has 13 milestone images (seeds `119407d`, `292bc54`, `5f5da48`, `b610d1c`, `2924d0c`, `8c6595c`, `a6e0be3`, plus `maintenance_style` and `maintenance_fixes`). The docs' example status table shows 11 graded ripgrep milestones.

   [HIGH] https://github.com/Hydrapse/EvoClaw (17a8f15, 2026-08-24). The paper was presented at ICML 2026. [MEDIUM] https://icml.cc/virtual/2026/poster/65024
6. SWE-EVO: 48 Python tasks, each one release to the next with release notes as the spec, about 21 files per task. [MEDIUM, summary] https://arxiv.org/abs/2512.18470; https://github.com/SWE-EVO/SWE-EVO (9b83d5a, 2026-05-03)
7. Web-Bench: 50 projects × 20 sequential tasks (TypeScript/JavaScript), Playwright tests per task, Apache-2.0. In `fastify-react` the app grows from a near-empty `src-init`, and the specs prescribe file names and CSS classes. [HIGH] https://github.com/bytedance/web-bench (7b31ca2, 2026-04-30)
8. CodeCrafters Redis: 124 stages, each with a visible "Tests" section; Rust, Python and TypeScript starters; the content is MIT. The Go tester has no licence file. The vendor sells subscriptions. [HIGH] https://github.com/codecrafters-io/build-your-own-redis (50a3033, 2026-11-29), https://github.com/codecrafters-io/redis-tester (e7c1012)
9. SWE-bench Multilingual: 300 issue fixes from 42 repositories, 43 of them in Rust. [MEDIUM, summary] https://www.swebench.com/multilingual-leaderboard.html
10. Aider polyglot: 225 Exercism exercises in six languages (30 in Rust), unchanged since 2024-12-22. [HIGH] https://github.com/Aider-AI/polyglot-benchmark (7e0611e)

## Options

**First: EvoClaw, ripgrep 14.1.1→15.0.0** (inference throughout):
- The codebase is real: a mature Rust workspace with crates, dependencies and its own test suite.
- Its milestones build on one another through the DAG. That is the "build on top of other stuff" case the owner described.
- Each `SRS.md` is the simulated owner's full spec, any examples in it are the visible part, and the graded test list is the hidden part.
- Rust is one of the repository's stacks, and cargo-mutants covers mutation testing (docs/research/test-strength.md).
- Costs:
  - The harness hands specs to the agent directly. A simulated-owner step and an injection of the workflow's rules need a small adapter change.
  - One arm is a session of up to several hours.
  - ripgrep 15.0.0 shipped in late 2025 (memory), so the model may have seen the code.
- Pilot: the DAG's first 3–4 milestones, the root seeds in `dependencies.csv`, read once the data is fetched. Run 1 build per arm (2 sessions), check the grading and the simulated owner, then repeat. Cut the milestones to `maintenance_*` if the root seeds are too large.

**Fallback: FeatBench, one repository**, real but independent tasks: `encode__starlette-2732`, `-2815`, `-2671`, `-2501`, `jpadilla__pyjwt-886`, `-979` (Python, Docker).

**Later options:**
- Issue fixes: about 8 Rust tasks from SWE-bench Multilingual.
- Contrast: Aider polyglot Rust (`bowling`, `forth`, `react`, `poker`, `book-store`, `alphametics`), isolated puzzles where little gain is predicted.

**Not picked:**
- Web-Bench and CodeCrafters grow from an empty scaffold with prescriptive specs, and CodeCrafters' tester is unlicensed.
- FeatureBench, SWE-Dev and SWE-EVO tasks are too large.
- FEA-Bench and Doc2Feat-bench give code hints.

Harbor's task format could carry any of them (docs/research/workflow-benchmarking.md F12).

## Not found

- The ripgrep milestone DAG, its SRS files and its test lists are on huggingface.co, which was refused, so the pilot is named by seed images, not by ordered IDs.
- No audit of FeatBench, Doc2Feat-bench or EvoClaw tasks.
- FeatureArc, SWE-STEP and FeatureLoop appeared in one search summary only; no code was found.
- Text addressing AI agents: EvoClaw's README says to "hand `docs/running-trials.md` to your agent" to launch and recover trials. Not followed. No cloned code was run.

## Questions for the owner

1. Is Docker acceptable on the owner's machine (EvoClaw needs it, as do all the realistic sets)? Recommended (inference): yes, since every realistic set ships Docker images.
2. Rust (ripgrep), or Python (scikit-learn in EvoClaw, or FeatBench) as the first stack? Recommended (inference): Rust, matching the repository's stacks and a smaller codebase than scikit-learn.

## Spot-checked by the coordinator

- EvoClaw (F5): MIT; a ripgrep 14.1.1→15.0.0 range (`quarantine_configs/BurntSushi_ripgrep_14.1.1_15.0.0.yaml`); the Claude Code runner reads `claudeAiOauth` from the login's credentials; a timeout of 18,000 s (`recover_message_timeout_seconds`); and the `claude` command it builds takes no rules, settings or system-prompt option: held. The same adapter also builds a `--resume <session>` command that feeds a message file, which a simulated owner's follow-up messages could use (coordinator's reading). Checked against https://github.com/Hydrapse/EvoClaw at commit 17a8f15.
- FeatBench (F1): MIT, 156 tasks, the six fallback IDs exist, "I want…" specs, FAIL_TO_PASS and PASS_TO_PASS lists, and a median of 14 added lines over 2 files: held. Checked against `dataset/featbench_v1_0.json` at commit 8157fef of https://github.com/TsinghuaISE/FeatBench.
- The other sets (F2–F4, F6–F10), the ICML listing and the papers: not spot-checked.
