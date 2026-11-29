# The workflow benchmark

Tools for the pilot in [`docs/benchmark-plan.md`](../docs/benchmark-plan.md): a bare Claude Code against the same Claude Code with this repository's workflow, on three real ripgrep milestones from EvoClaw, each driven by a simulated owner and graded by ripgrep's own tests, which the agent never sees.

| File | What it is |
| --- | --- |
| `run_build.py` | One build: one milestone, one arm. Wraps EvoClaw's single-milestone runner |
| `owner_loop.py` | The simulated owner's conversation with the agent, and Claude Code's JSON output |
| `owner-prompt.md` | The simulated owner's system prompt; `{spec}` is the milestone's `SRS.md` |
| `ripgrep-AGENTS.md` | The project `AGENTS.md` the workflow arm gets |
| `Dockerfile.tools` | The agent's image: the milestone image plus vendored crates, clippy, rustfmt, cargo-mutants |
| `check_grader.py` | Checks the grader on a milestone with ripgrep's real change before any agent runs |
| `count.py` | Turns the builds into one table of counts |
| `test_*.py` | Tests with stand-ins for Claude Code and EvoClaw (`make test` runs them) |
| `HANDOFF.md` | What a local session does next: setup, the checks, the pilot |

## What is checked and what is not

Checked in a cloud session: the owner loop and the counting (unit tests), the workflow arm's setup inside a real milestone container (rules, skills, `AGENTS.md`, the commit hook), and that EvoClaw's runner accepts the arguments. Not yet run, because that session's sandbox forbids what EvoClaw's containers need (raised file limits, network control, internet inside containers): the tools image build, a whole build, and the grader. Steps 1 and 2 of "Run the pilot" are those checks.

## Setup, once (Linux or WSL 2 on Windows)

1. Docker, Python 3.10 or later, git, and Claude Code logged in with the subscription, in one of two ways. `run_build.py` stops before any container starts if it finds neither.
   - A long-lived token: run `claude setup-token` once, then in each shell that runs builds read it in without echoing it or leaving it in the shell history:

     ```bash
     read -rs CLAUDE_CODE_OAUTH_TOKEN && export CLAUDE_CODE_OAUTH_TOKEN
     ```

     `run_build.py` passes it by name only (`-e CLAUDE_CODE_OAUTH_TOKEN`) to the `docker exec` that runs or resumes the agent, so its value is never on a command line or in a log, and never in the container's config, where `docker inspect` would show it; the simulated owner uses it too. In Claude Code it ranks above a stored login.
   - A stored login (`claude`, then `/login`): on Linux and WSL it is the file `~/.claude/.credentials.json`, which EvoClaw copies into each agent container.
2. EvoClaw and its data at the pinned version:

   ```bash
   git clone https://github.com/Hydrapse/EvoClaw ~/EvoClaw
   ```

   ```bash
   cd ~/EvoClaw && python3 -m venv .venv && .venv/bin/pip install pyyaml pathspec ast-grep-cli
   ```

   ```bash
   git lfs install && git clone https://huggingface.co/datasets/DeepCommit-ai/SWE-Milestone-data ~/SWE-Milestone-data
   ```

   ```bash
   git -C ~/SWE-Milestone-data checkout v1.0.2
   ```

3. The images: log in to Docker Hub first (`docker login`), since anonymous pulls are rate-limited. Pull only ripgrep's base, base-offline and the three pilot milestones:

   ```bash
   cd ~/EvoClaw && grep -E 'ripgrep_14.1.1_15.0.0__(base|base-offline|milestone_seed_5f5da48_1_sub-01|milestone_seed_5f5da48_1_sub-02|milestone_seed_a6e0be3_1_sub-01):' manifests/digests-v1.0.2.tsv | while read -r local hub; do docker pull "$hub" && docker tag "$hub" "$local"; done
   ```

## Run the pilot

Use EvoClaw's Python for every command (`~/EvoClaw/.venv/bin/python`); `R=~/benchmark-runs`, `D=~/SWE-Milestone-data/BurntSushi_ripgrep_14.1.1_15.0.0`.

1. Check the grader on each pilot milestone. Each must print `grader check: PASSED`; stop if one does not.

   ```bash
   ~/EvoClaw/.venv/bin/python benchmark/check_grader.py --evoclaw ~/EvoClaw --data ~/SWE-Milestone-data/BurntSushi_ripgrep_14.1.1_15.0.0 --milestone milestone_seed_5f5da48_1_sub-01 --out ~/benchmark-runs
   ```

2. A trial build on a milestone outside the pilot, to see the whole path work and what one build costs (read `/status` in Claude Code before and after). `milestone_seed_2924d0c_1` is small; pull its image as in setup step 3 first. Read its `conversation.jsonl`: the owner should ask in its own words, answer questions, and end with `DONE` or `STUCK`.

   ```bash
   ~/EvoClaw/.venv/bin/python benchmark/run_build.py --evoclaw ~/EvoClaw --data ~/SWE-Milestone-data/BurntSushi_ripgrep_14.1.1_15.0.0 --milestone milestone_seed_2924d0c_1 --arm workflow --rep 0 --out ~/benchmark-runs/trial
   ```

3. The pilot: each of the three milestones once per arm, six builds. Alternate which arm goes first from one milestone to the next.

   ```bash
   ~/EvoClaw/.venv/bin/python benchmark/run_build.py --evoclaw ~/EvoClaw --data ~/SWE-Milestone-data/BurntSushi_ripgrep_14.1.1_15.0.0 --milestone milestone_seed_5f5da48_1_sub-01 --arm bare --rep 1 --out ~/benchmark-runs
   ```

4. The table:

   ```bash
   python3 benchmark/count.py ~/benchmark-runs
   ```

Each build writes under `<out>/<milestone>/<arm>-<rep>/`: `conversation.jsonl` (every owner and agent message), `exchange.json` (the counts), and `evoclaw/` (EvoClaw's logs, the source snapshot and `evaluation/evaluation_result.json`). Keep the whole directory: Claude Code's own transcripts age out after 30 days.

With `CLAUDE_CODE_OAUTH_TOKEN` set, the agent has the token in its environment and full permissions, and EvoClaw copies tool output into `evoclaw/log/`, so one `env` by the agent would put the token in a kept file. After each build, even a failed one, `run_build.py` scans that build's directory for the token's value. If it finds it, it prints the paths (never the value) and exits non-zero: delete or clean those files before sharing anything from the build, and consider revoking the token.

The model and effort default to `opus` and the CLI's default for both arms; the simulated owner runs on `sonnet`. Change them with `--model`, `--effort` and `--owner-model`, the same for every build.

The agent's Claude Code is pinned to one exact version for every build, 2.1.326 by default (the stable channel on 2026-11-29); change it with `--agent-version`, which takes only an exact `x.y.z`, the same for every build. EvoClaw installs that version in the container with its auto-updater off, but on this path it never checks the result, so `run_build.py` reads `claude --version` in the container itself and stops the build before the owner's first message if it shows another version, no version, or does not answer within two minutes. `exchange.json` records the pin as `agent_version` and what the container showed as `agent_version_found`, beside `host_claude_version`, the simulated owner's CLI on the host.
