# Research: benchmarking an AI coding workflow

Date: 2026-11-29 · Depth: normal
Volatility: fast
Question: What existing work measures whether a workflow given to an AI coding agent (rules files, test-first steps, separate-agent review, gates) improves outcomes against a bare setup, and which of its methods, benchmarks or harnesses could a solo developer reuse at modest cost, within a few days of runs on one Claude Pro subscription?
Feeds: idea 12 in docs/ideas.md and its budget (D186)
Used: 23 searches, 21 sources (budget: about 25 and 20). arxiv.org could not be fetched, so every paper below is from search summaries only.

## Answer

Controlled studies of rules files find small or null effects on task success, and larger effects on cost (F1–F5). At a solo scale, pass rate can show only very large differences, but tokens and time show moderate ones (F8, F11). Published variance work says one run per task is not enough, and that pass@k and pass^k should be reported as bounds (F8, F9). The reusable parts are a paired design (the same tasks with and without the rules, checked by tests), planted bugs, and small harnesses that already do this: ablate, Harbor, Inspect (F11–F14). Inference: a planted-bug review comparison plus a paired run on 8–10 small tasks fits a few days on Pro. Full public benchmarks do not.

## Findings

Rules files and process steps
1. Context files: across agents, LLM-written files cut success about 3% and raised cost over 20%. Developer-written files gained about 4%. Python only, 138 instances. [MEDIUM] https://arxiv.org/abs/2602.11988 (ICLR 2026)
2. Random rules helped as much as expert rules (+13.8 points, on a subset of SWE-bench Verified, more than 5,000 Claude Code runs). Every rule that helped on its own was a "do not" rule. [MEDIUM] https://arxiv.org/abs/2604.11088 (v2, 2026-05-28)
3. 17 tasks, Claude Code and Codex, 3 repeats each, 288 runs: a "bounded null" (effect ≤10 points for Claude, ≤15 for Codex). Agents failed on skill, not on missing repository knowledge. [MEDIUM] https://arxiv.org/abs/2607.27250 (REALM 2026)
4. 1,650 Claude Code sessions varied a config file's size, position, layout and conflicts. No effect on adherence survived correction. Adherence fell within a session. [MEDIUM] https://arxiv.org/abs/2605.10039 (2026-05-11)
5. AGENTS.md: median runtime −28.6%, output tokens −16.6%, similar completion (10 repositories, 124 PRs). [MEDIUM, figures via secondary notes] https://arxiv.org/abs/2601.20404
6. TDD procedure alone, without test context, raised regressions from 6.08% to 9.94% (small open models, 100 and 25 instances). A test-impact skill lowered them to 1.82%. [MEDIUM] https://arxiv.org/abs/2603.17973. TDD infrastructure added 34–48 points on web-app generation. [MEDIUM] https://arxiv.org/abs/2605.17242. An informal TDD-in-the-loop trial gave "no clear cut signals". [LOW, Thoughtworks sells consulting] https://martinfowler.com/articles/exploring-gen-ai/tdd-in-the-agent-loop.html
7. Review agents: the best caught about 80% of human-found bugs before merge (top 5 comments, 1,800 tasks). [MEDIUM] https://arxiv.org/abs/2610.13668. Vendors benchmark themselves and win. [LOW, vendor] https://deepsource.com/blog/ai-code-review-benchmarks

Variance and cost
8. 60,000 SWE-bench Verified trajectories: single-run pass@1 varied 2.2–6.0 points, even at temperature 0. The authors advise several runs per task, a power analysis, and pass@k and pass^k as bounds. [MEDIUM] https://arxiv.org/abs/2602.07150 (ICLR 2026). A follow-up puts a 2-point gain at about 9 runs. [MEDIUM] https://arxiv.org/abs/2609.33812
9. Anthropic advises deterministic graders for coding agents, several trials per task, and pass^k for consistency. [MEDIUM] https://www.anthropic.com/engineering/demystifying-evals-for-ai-agents (2026-01-09; also docs/research/agent-ui-testing.md F8)
10. Cost: HAL lists $464–$506 per run of the 50-task SWE-bench Verified Mini with SWE-agent. [MEDIUM] https://hal.cs.princeton.edu/swebench_verified_mini. Verified is contaminated, and OpenAI stopped reporting it. [LOW, vendor] https://openai.com/index/why-we-no-longer-evaluate-swe-bench-verified/. Passing tests ≠ mergeable: maintainers would merge about 24 points fewer PRs than the grader passed. [MEDIUM] https://metr.org/notes/2026-03-10-many-swe-bench-passing-prs-would-not-be-merged-into-main/

Harnesses (source read)
11. ablate-cli 0.5.1 (2026-07-28) runs `claude` N times under config A and config B in git worktrees, with deterministic assertions only and "No LLM judge". It reports a paired bootstrap interval and EQUIVALENT or INCONCLUSIVE verdicts. 8 tasks × 5 trials resolves about 32 points of pass rate but about 16% of tokens. `compare` costs about $28 on Sonnet. `--bare` needs an API key; a subscription login (`--injection native`) lets user config leak into the trials. [HIGH source; LOW maturity, one author, 2 releases] https://pypi.org/project/ablate-cli/
12. Harbor 0.27.0 (2026-11-21) is Terminal-Bench's harness. A task is `instruction.md`, an environment, and `tests/test.sh`, which writes a reward. It provides `-k` attempts, pass@k for 0/1 rewards, per-trial cost and timing, and `--skill` injection. Its Claude Code agent accepts `CLAUDE_CODE_OAUTH_TOKEN`. It needs Docker. [HIGH] https://github.com/harbor-framework/harbor
13. inspect-ai 0.3.292 has `epochs` and a `pass_at` reducer. inspect-swe 0.3.3 runs Claude Code with `system_prompt` and `skills`. [HIGH] https://pypi.org/project/inspect-ai/, https://pypi.org/project/inspect-swe/
14. Anthropic's skill-creator runs `with_skill` against `without_skill` in the same turn and reports pass rate, time and tokens as mean ± stddev. Its grader is an LLM agent, which conflicts with D60. [HIGH] https://github.com/anthropics/skills/tree/main/skills/skill-creator (commit e4bb5d9, 2026-11-16)
15. SWE-smith injects bugs that break existing tests in a Python repository: one way to make planted bugs. [MEDIUM] https://arxiv.org/abs/2504.21798

Pro limits
16. Pro has a five-hour session limit and a weekly limit, shared across Claude and Claude Code. Max is 5× Pro. A set `ANTHROPIC_API_KEY` bills the API instead. The current page states no number of runs or tokens. [HIGH] https://support.claude.com/en/articles/11145838-use-claude-code-with-your-pro-max-or-ultra-plan. The five-hour limits were doubled on 2026-05-06. [HIGH, search summary] https://www.anthropic.com/news/higher-limits-spacex

## Options

Run counts are inference. How many runs fit one Pro window is unknown (F16), so each option starts with a pilot of 3 runs and reads `/status` before and after.

- **A. Planted-bug review, paired.** Take 10–15 bugs planted in small diffs (mutants or SWE-smith style). Give each to a reviewer with the review brief and with a bare "review this diff", 2 repeats: about 40–60 short runs (minutes each), a day or two. Pass is deterministic: the structured finding names the planted file and line. A judge may only lower a pass (D60). The result is reported as counts per bug (D96). It is the cheapest signal on the step the workflow leans on most.
- **B. Paired small-task suite.** 8–10 tasks pinned to a commit, with hidden tests plus a mutation run on the agent's own tests (docs/research/test-strength.md). The bare setup and the rules each get 3 repeats: 48–60 runs. Runs with the full workflow (subagents, review) cost several times more than bare runs (inference), so this takes 2–4 days. A deterministic check decides. Tokens and time give a signal; pass rate shows only large gaps (F11). Harness: ablate (light, but use a clean config directory on Pro), Harbor (Docker, accepts a subscription token), or a shell script around `claude -p` with worktrees.
- **C. Switch one rule off in normal work.** It needs no extra runs, but takes weeks of calendar time, is confounded by which tasks happen to come along, and gives a few counts (D96). No check decides.
- **D. Public benchmarks.** Terminal-Bench 2.0 or SWE-bench Verified Mini: hundreds of dollars per run (F10), contaminated, and not shaped like this workflow. They are prior art only.

Best fit for the budget (inference): A first, then B at 8 tasks × 3 repeats if A shows a difference worth measuring.

## Not found

- arxiv.org and every other web host failed to resolve in this session, so WebFetch failed. Papers are cited from search summaries; their figures are unverified against full text. GitHub and PyPI sources were read through git and pip.
- No official count of Claude Code runs per Pro window. No check of whether the subscription terms allow scripted or headless runs.
- No study that compares a separate reviewer agent with the author agent's self-review.
- Page that addressed AI agents: Harbor's `docs-mintlify/ai-agents.mdx` tells coding agents to add its docs MCP server (`claude mcp add ... harbor-docs`). Ignored.

## Questions for the owner

1. A hand-written script, or an existing harness (ablate, Harbor)? Recommended (inference): a short script around `claude -p` and worktrees for option A, with Harbor's task format for B. ablate is young and wants an API key for clean isolation.
2. Stay strictly on Pro, or allow a capped API spend (about $30) for clean `--bare` runs? Recommended (inference): Pro only, as instructed, with a clean config directory per run.
3. Which outcome decides: planted bugs caught, or tokens and time? Recommended (inference): planted bugs caught as the deciding count, with tokens and time reported beside it.

## Spot-checked by the coordinator

- Pro and Max have a five-hour session limit and a weekly limit, Claude and Claude Code count against the same limits, a set `ANTHROPIC_API_KEY` is used instead of the subscription, and the page gives no number of runs or tokens (F16): held. Checked against https://support.claude.com/en/articles/11145838-use-claude-code-with-your-pro-max-or-ultra-plan on 2026-11-29. "Max is 5× Pro" was not found on that page: not checked.
- ablate-cli 0.5.1 (uploaded 2026-07-28, two releases): "No LLM judge, anywhere"; a paired cluster bootstrap; EQUIVALENT and INCONCLUSIVE verdicts; an 8-task × 5-trial run resolves about 32 points of pass rate and about 16% of tokens; `--bare` needs `ANTHROPIC_API_KEY`, and without one your own hooks, plugins and MCP servers are in play (F11): held. Checked against the 0.5.1 wheel's METADATA and `ablate/cli.py` from https://pypi.org/project/ablate-cli/.
- The papers (F1–F8, F10, F15) and HAL's cost figure: not spot-checked. arxiv.org and hal.cs.princeton.edu were refused by this session's network, so they stand as search-summary leads only.
