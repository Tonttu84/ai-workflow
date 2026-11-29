# Research: measuring human effort and simulated users in AI coding work

Date: 2026-11-29 · Depth: normal
Volatility: fast
Question: How do existing studies and tools measure the human effort that goes into AI-assisted coding (prompts, corrections, interventions, time), and can an LLM agent acting as a simulated user, from a fixed spec and in a fresh context, stand in for the human so that a bare coding agent and one with a workflow of rules and automated review passes can be compared fairly on quality against human effort?
Feeds: D187 and the design of idea 12 in docs/ideas.md
Used: 19 searches, 15 sources (budget: about 20 and 15). arxiv.org, huggingface.co and metr.org were refused by the network, so every paper and METR figure below is from search summaries only.

## Answer

Studies measure human effort as time (screen recordings or self-report), as interventions per session, and as active minutes counted from transcript timestamps; no standard "interventions per task" metric was found (F7–F9). Simulated users are established in agent benchmarks: an LLM holds the full spec, answers only from it, and ends on a stop signal or a turn cap (F1–F3). Studies against real people find them more cooperative and more uniform than humans, and quick to give everything up front (F4–F6). Inference: a simulated user can make the comparison between the two setups fair, since both arms meet the same user who has learned nothing, but its counts measure simulated work, not the owner's, and the claim must say so.

## Findings

Simulated users (source read)
1. τ²-bench's simulator must "never make up" information, must "disclose information progressively", and emits `###STOP###` when the goal is met or `###OUT-OF-SCOPE###` when the scenario runs out; 100 steps at most. [HIGH] https://github.com/sierra-research/tau2-bench (2.0.0, commit 768f3d8, 2026-11-20)
2. Ambig-SWE gives the agent a summarized issue; a GPT-4o "GitHub user" holds the full issue, answers only what is asked (else "I don't have that information") for 3 turns. [HIGH] https://github.com/sani903/InteractiveSWEAgents (commit 00421fe, 2026-09-21). Asking recovered much lost performance, but models seldom asked. [MEDIUM, summary] https://arxiv.org/abs/2502.13069
3. ColBench's simulator answers in two sentences from hidden information only, never with code; the agent ends the dialogue (10 steps at most), and hidden unit tests score it. [HIGH] https://github.com/facebookresearch/sweet_rl (commit 38daf2a, 2025-05-05)

Simulator fidelity
4. 451 people replaced τ-bench's simulator on 165 tasks: the best of 31 simulators scored 76.0 on a realism index against 92.9 for humans; simulators were more cooperative and gave information up front. [MEDIUM, summary] https://arxiv.org/abs/2603.11245
5. Agent success shifted by up to 9 points with the choice of user model; simulated users were more polite and asked more. [MEDIUM, summary] https://arxiv.org/abs/2601.17087. Premature disclosure is the commonest simulator failure and barely moves the pass rate. [MEDIUM, summary] https://arxiv.org/abs/2609.38043
6. 24 simulators on coding and writing chats: a classifier told simulated from real at ≥90% accuracy; the gap was smaller for coding. [MEDIUM, summary] https://arxiv.org/abs/2605.07847

Human-effort measures
7. METR's RCT: 16 developers, 246 issues randomized to AI allowed or not, screen recordings and self-reported time. They took 19% longer with AI and still believed they were 20% faster. [MEDIUM, summary] https://arxiv.org/abs/2507.09089
8. METR counts with-AI time as the 10-minute windows that hold at least one user-typed message in Claude Code transcripts (7 staff, a month), following earlier work at Anthropic. [MEDIUM, summary] https://metr.org/notes/2026-02-17-exploratory-transcript-analysis-for-estimating-time-savings-from-coding-agents/
9. Anthropic counts human interventions per Claude Code session (5.4 down to 3.3, internal, August to December) and finds Claude stops to ask for clarification more often than humans interrupt it. [MEDIUM] https://www.anthropic.com/research/measuring-agent-autonomy (2026-02-18)

Claude Code records
10. Transcripts are JSONL under `~/.claude/projects/`; "the entry format is internal ... and changes between versions"; retention defaults to 30 days. [HIGH] https://code.claude.com/docs/en/sessions.md (fetched 2026-11-29). Observed in 2.1.332: tool results are `user` entries too (140 of 158 in one session); typed prompts carry `origin.kind: "human"`. [HIGH, observed, undocumented]
11. The `UserPromptSubmit` hook receives the prompt, `session_id` and `transcript_path`, but also fires on scheduled tasks, background subagent reports and messages from other sessions. `claude -p --resume <id>` continues a session from a script. [HIGH] https://code.claude.com/docs/en/hooks.md, https://code.claude.com/docs/en/headless.md (fetched 2026-11-29)

Credibility of a small study
12. Registered reports (MSR since 2020, EMSE, ICSME): the protocol and analysis plan are reviewed before data collection, and publication follows if the plan is kept, whatever the result. [MEDIUM, summary] https://conf.researchr.org/track/icsme-2026/icsme-2026-registered-reports, https://rd.springer.com/content/pdf/10.1007%2Fs10664-022-10277-5.pdf
13. Crossover experiments face carryover (learning from the first treatment); only about 3% of 67 such SE experiments modelled it. [MEDIUM, summary] https://arxiv.org/abs/2408.07594

## Options

Measuring human effort (all inference):
- **Typed messages, classified.** Count human-origin messages per build: the spec, answers to the agent's questions, corrections after the agent said "done", approvals. Deterministic once the rule is fixed. The format is internal (F10), so pin the version and copy transcripts at once.
- **A logging hook.** `UserPromptSubmit` writes each prompt with a timestamp (F11): a documented interface, but it must drop the non-human triggers.
- **Active minutes.** METR's 10-minute windows (F8): deterministic and coarse; meaningless for a simulator, so count words typed and words to read instead.
- **Recalled time.** Unreliable (F7); avoid.

Who plays the user:
- **The owner, counterbalanced.** Real fidelity, but carryover (F13): alternate which arm goes first per pair and report the order.
- **A simulated user.** A fresh context per build; the same prompt and model in both arms. Specified as the sources do (F1–F3): the full spec as hidden information; answer only what is asked, else "I don't know"; disclose progressively; never write code or name a fix; a turn cap; `DONE` when its visible acceptance examples pass, `STUCK` when the spec runs out. It never sees the hidden tests, and its `DONE` passes nothing (D60); a failed visible check after the agent says done is a correction. Bias: over-cooperation (F4, F5) makes questions cheap in both arms; the net direction is unknown. Cost: one model call per agent turn. Sampling varies, so repeat each build at least twice and report counts per task (D96).
- **A hybrid.** The simulator runs every pair; the owner runs a few pairs by hand to see whether the simulator's counts sit near the owner's.

## Not found

- arxiv.org, huggingface.co, metr.org and evals.alignment.org were refused; F2 (paper), F4–F8, F12 and F13 are search summaries only.
- No study that validates a simulated user against real developers in coding-agent sessions (F6 covers coding chats).
- No documented schema for the transcript fields used in F10.
- The Claude Code docs pages open with a note telling readers to fetch an index file (`llms.txt`); nothing to install or run. Not followed.

## Questions for the owner

1. Should the claim rest on a simulated user, the owner's own runs, or both? Recommended (inference): the hybrid, with the simulator's numbers as the headline and the owner's runs as a check, stated before the runs.
2. Do the workflow's owner-approval steps (walkthroughs, skips) count as human work? Recommended (inference): yes, every act the human must do counts, or the workflow's costs are hidden.

## Spot-checked by the coordinator

- τ²-bench's simulator rules (F1): "Never make up or hallucinate information", "Disclose information progressively", `###STOP###` and `###OUT-OF-SCOPE###`: held. The 100-step cap held only in part: `Orchestrator` defaults to `max_steps=100`, but `DEFAULT_MAX_STEPS` in `src/tau2/config.py` is 200. Checked against https://github.com/sierra-research/tau2-bench at commit 768f3d8.
- Claude Code transcripts (F10): "The entry format is internal to Claude Code and changes between versions", and the 30-day retention is set by `cleanupPeriodDays`: held. Checked against https://code.claude.com/docs/en/sessions.md on 2026-11-29.
- `UserPromptSubmit` also fires on scheduled tasks, background subagent reports and messages from other sessions (F11): held. Checked against https://code.claude.com/docs/en/hooks.md on 2026-11-29.
- Anthropic's interventions per session fell from 5.4 to 3.3 (F9): held. Checked against https://www.anthropic.com/research/measuring-agent-autonomy.
- The papers (F2's paper, F4–F8, F12, F13): not spot-checked; the hosts were refused by this session's network.
