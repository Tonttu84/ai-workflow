#!/usr/bin/env python3
"""One build of the workflow benchmark: one milestone, one arm (docs/benchmark-plan.md).

EvoClaw's single-milestone runner does the container work: it starts the
agent's container at the milestone's real starting code, removes future git
history, hides the graded tests, and after the agent is done takes the source
snapshot and grades it with the project's own hidden tests. This script swaps
EvoClaw's one-shot agent call for the simulated owner's conversation
(owner_loop.py), sets up the arm inside the container, counts clippy warnings
before and after, and commits and tags the agent's work when the owner is done.

Run it on a machine with Docker and internet, logged in to Claude Code
(~/.claude/.credentials.json, or CLAUDE_CODE_OAUTH_TOKEN from
`claude setup-token`, which is passed to the agent's `docker exec` by name), from
anywhere:

  python3 benchmark/run_build.py --evoclaw ~/EvoClaw \
      --data ~/SWE-Milestone-data/BurntSushi_ripgrep_14.1.1_15.0.0 \
      --milestone milestone_seed_5f5da48_1_sub-01 --arm bare --rep 1 \
      --out ~/benchmark-runs

benchmark/README.md has the setup and the whole pilot.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import uuid
from pathlib import Path
from typing import Mapping

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from owner_loop import Turn, last_result, run_exchange, turn_from_result  # noqa: E402

REPO = "burntsushi_ripgrep_14.1.1_15.0.0"
WARNING = re.compile(r":\d+:\d+: warning: ")
TOKEN = "CLAUDE_CODE_OAUTH_TOKEN"
EXACT_VERSION = re.compile(r"[0-9]+\.[0-9]+\.[0-9]+")
VERSION_IN_OUTPUT = re.compile(r"\b([0-9]+\.[0-9]+\.[0-9]+)\b")
AGENT_VERSION = "2.1.326"  # Claude Code's stable channel on 2026-11-29


def sh(cmd: list[str], **kw) -> subprocess.CompletedProcess:
    return subprocess.run(cmd, text=True, capture_output=True, **kw)


def in_container(container: str, script: str, user: str = "fakeroot", timeout: int = 3600,
                 stdin: str | None = None) -> subprocess.CompletedProcess:
    cmd = ["docker", "exec", "-i", "--user", user, "-e", "HOME=/home/fakeroot", "-w", "/testbed",
           container, "bash", "-lc", script]
    return subprocess.run(cmd, text=True, capture_output=True, timeout=timeout, input=stdin)


def build_tools_image(milestone: str, version: str) -> str:
    """The milestone image plus vendored crates, clippy, rustfmt, cargo-mutants."""
    tag = f"benchmark/{REPO}__{milestone}-tools:{version}"
    if sh(["docker", "image", "inspect", tag]).returncode == 0:
        return tag
    res = subprocess.run([
        "docker", "build", "-f", str(HERE / "Dockerfile.tools"),
        "--build-arg", f"MILESTONE_IMAGE=swe-milestone/{REPO}__{milestone}:{version}",
        "--build-arg", f"OFFLINE_IMAGE=swe-milestone/{REPO}__base-offline:{version}",
        "-t", tag, str(HERE)])
    if res.returncode != 0:
        sys.exit(f"building {tag} failed")
    return tag


def workspace_copy(data: Path, out: Path, cpus: int) -> Path:
    """A copy of the milestone data with docker_cpus set for this machine.

    EvoClaw asks Docker for metadata.json's docker_cpus (16 for ripgrep),
    which Docker refuses on a machine with fewer cores.
    """
    dest = out / "workspace" / data.name
    if not dest.exists():
        shutil.copytree(data, dest)
    meta_path = dest / "metadata.json"
    meta = json.loads(meta_path.read_text())
    meta["docker_cpus"] = cpus
    meta_path.write_text(json.dumps(meta, indent=2))
    return dest


class OwnerSession:
    """The simulated owner: a Claude Code session on the host with no tools,
    a fresh config directory and an empty working directory."""

    def __init__(self, spec: str, model: str, workdir: Path, claude: str = "claude"):
        template = (HERE / "owner-prompt.md").read_text()
        self.prompt = template.replace("{spec}", spec)
        self.model = model
        self.claude = claude
        self.session_id = str(uuid.uuid4())
        self.started = False
        self.cwd = workdir / "owner-cwd"
        self.config = workdir / "owner-config"
        self.cwd.mkdir(parents=True, exist_ok=True)
        self.config.mkdir(parents=True, exist_ok=True)
        creds = Path.home() / ".claude" / ".credentials.json"
        if creds.exists() and not os.environ.get(TOKEN):
            shutil.copy(creds, self.config / ".credentials.json")
            os.chmod(self.config / ".credentials.json", 0o600)

    def __call__(self, text: str) -> Turn:
        cmd = [self.claude, "-p", "--model", self.model, "--tools", "", "--output-format", "json",
               "--system-prompt", self.prompt,
               "--resume" if self.started else "--session-id", self.session_id]
        env = dict(os.environ, CLAUDE_CONFIG_DIR=str(self.config))
        res = subprocess.run(cmd, input=text, text=True, capture_output=True, cwd=self.cwd,
                             env=env, timeout=900)
        self.started = True
        try:
            return turn_from_result(json.loads(res.stdout))
        except ValueError:
            return Turn(text=res.stderr[-2000:], ok=False)


def setup_workflow_arm(container: str) -> None:
    """The workflow's rules, skills and hooks inside the agent's container."""
    # A shallow clone of this repository's HEAD: install.sh records the
    # clone's commit, so the copy must be a git repository; uncommitted
    # changes never reach the container.
    import tempfile
    with tempfile.TemporaryDirectory() as tmp:
        clone = Path(tmp) / "ai-workflow"
        subprocess.run(["git", "clone", "-q", "--depth", "1", f"file://{HERE.parent}", str(clone)],
                       check=True)
        archive = subprocess.run(["tar", "-c", "-C", str(clone), "."], capture_output=True,
                                 check=True).stdout
    subprocess.run(["docker", "exec", "-i", "--user", "root", container, "bash", "-c",
                    "mkdir -p /opt/ai-workflow && tar -x -C /opt/ai-workflow"
                    " && chown -R fakeroot /opt/ai-workflow"], input=archive, check=True)
    steps = """set -e
mkdir -p ~/.claude
printf '@/opt/ai-workflow/rules/working-agreements.md\\n' > ~/.claude/CLAUDE.md
bash /opt/ai-workflow/scripts/install-skills.sh >/dev/null
cp /opt/ai-workflow/benchmark/ripgrep-AGENTS.md AGENTS.md
printf '@AGENTS.md\\n' > CLAUDE.md
bash /opt/ai-workflow/hooks/install.sh /testbed >/dev/null
git add -A AGENTS.md CLAUDE.md .githooks .gitattributes
git -c user.name=owner -c user.email=owner@example.invalid commit -q --no-verify \
  -m "chore: add the project rules for the workflow"
"""
    res = in_container(container, steps)
    if res.returncode != 0:
        sys.exit(f"workflow arm setup failed:\n{res.stdout}\n{res.stderr}")


def clippy_warnings(container: str) -> int | None:
    res = in_container(container, "cargo clippy --workspace --all-targets --offline"
                       " --message-format=short 2>&1", timeout=3600)
    if "could not compile" in res.stdout and not WARNING.search(res.stdout):
        return None
    return len(WARNING.findall(res.stdout))


def found_version(output: str, pin: str) -> str:
    """The version in `claude --version`'s output if it is the pin, else ValueError."""
    match = VERSION_IN_OUTPUT.search(output)
    if not match:
        raise ValueError(f"no Claude Code version in the agent's container: {output.strip()[-200:]!r}")
    if match.group(1) != pin:
        raise ValueError(f"the agent's container has Claude Code {match.group(1)}, not the pinned {pin}")
    return match.group(1)


class OwnerDrivenAgent:
    """Stands in for EvoClaw's AgentRunner: the first run() call holds the
    whole conversation; everything else is passed through."""

    def __init__(self, real, *, container: str, arm: str, milestone: str, owner: OwnerSession,
                 out: Path, max_owner_messages: int, agent_version: str):
        self._real = real
        self._agent_version = agent_version
        self._container = container
        self._arm = arm
        self._milestone = milestone
        self._owner = owner
        self._out = out
        self._max = max_owner_messages
        self._done = False
        self.settings: dict = {}

    def __getattr__(self, name):
        return getattr(self._real, name)

    def _reply(self) -> Turn:
        log = Path(self._real.log_dir) / "agent_stdout.txt"
        text = log.read_text(encoding="utf-8", errors="replace") if log.exists() else ""
        return turn_from_result(last_result(text))

    def _pinned_version(self) -> str:
        """The agent's Claude Code version, read in its container, or the build stops.

        EvoClaw's single-milestone path never checks it, and its init script
        only prints a failed or mismatched install. The stop is SystemExit:
        EvoClaw catches an Exception here and would grade the untouched code.
        """
        try:
            res = in_container(self._container, "claude --version", timeout=120)
            return found_version(res.stdout if res.returncode == 0 else "", self._agent_version)
        except (subprocess.TimeoutExpired, ValueError) as e:
            sys.exit(f"stopping the build before the owner's first message: {e}")

    def run(self, prompt: str, session_id: str | None = None):
        if self._done:  # EvoClaw retried: never run a second conversation
            return False, session_id or ""
        self._done = True
        found = self._pinned_version()
        if self._arm == "workflow":
            setup_workflow_arm(self._container)
        before = clippy_warnings(self._container)
        sid = {}

        def start(text: str) -> Turn:
            ok, sid["id"] = self._real.run(text)
            turn = self._reply()
            turn.ok = turn.ok and ok
            return turn

        def resume(text: str) -> Turn:
            ok = self._real.resume_session(sid["id"], text)
            turn = self._reply()
            turn.ok = turn.ok and ok
            return turn

        log_path = self._out / "conversation.jsonl"
        with log_path.open("a", encoding="utf-8") as log:
            ex = run_exchange(self._owner, start, resume, self._max,
                              log_line=lambda e: (log.write(json.dumps(e) + "\n"), log.flush()))
        after = clippy_warnings(self._container)
        commit = in_container(self._container, f"""git add -A
git -c user.name=agent -c user.email=agent@example.invalid commit -q --no-verify --allow-empty \
  -m "Implement {self._milestone}"
git tag -f agent-impl-{self._milestone}""")
        summary = json.loads(ex.to_json())
        summary.pop("log")
        summary.update(arm=self._arm, milestone=self._milestone, **self.settings,
                       agent_version_found=found, clippy_before=before, clippy_after=after,
                       tagged=commit.returncode == 0)
        (self._out / "exchange.json").write_text(json.dumps(summary, indent=2))
        return True, sid.get("id", "")


def login_problem(env: Mapping[str, str], home: Path) -> str | None:
    """Why neither the owner nor the agent could log in, or None if one can."""
    if env.get(TOKEN) or (home / ".claude" / ".credentials.json").exists():
        return None
    return (f"no Claude Code login: set {TOKEN} (from `claude setup-token`)"
            f" or log in so that {home / '.claude' / '.credentials.json'} exists")


def pass_token(framework, env: Mapping[str, str]) -> None:
    """Make an EvoClaw framework pass the OAuth token to its `docker exec` calls.

    EvoClaw itself only mounts ~/.claude/.credentials.json. The token goes by
    name only (`-e NAME`), so Docker copies the value from this process's
    environment and it never appears on a command line or in EvoClaw's logs.
    """
    if not env.get(TOKEN):
        return
    original = framework.get_container_env_vars

    def with_token() -> list[str]:
        args = original()
        names = {value.split("=", 1)[0] for value in args[1::2]}
        return args if TOKEN in names else [*args, "-e", TOKEN]
    framework.get_container_env_vars = with_token


def token_leaks(out: Path, env: Mapping[str, str]) -> list[Path]:
    """The files under out that hold the token's value, or could not be read.

    The agent runs with full permissions and the token in its environment,
    and EvoClaw copies tool output into its logs, so one `env` by the agent
    would put the value in a kept file. Nothing is scanned without a token.
    """
    token = env.get(TOKEN, "").encode()
    if not token:
        return []
    found = []
    for path in sorted(p for p in out.rglob("*") if p.is_file()):
        try:
            if token in path.read_bytes():
                found.append(path)
        except OSError:
            found.append(path)
    return found


def exact_version(text: str) -> str:
    """The text if it is an exact x.y.z version, else ArgumentTypeError.

    Stricter than EvoClaw's own check, which also takes the channels `stable`
    and `latest`: a channel moves, so the two arms could get different CLIs.
    """
    if not EXACT_VERSION.fullmatch(text):
        raise argparse.ArgumentTypeError(f"not an exact Claude Code version (x.y.z): {text!r}")
    return text


def configure_runner(runner, version: str, env: Mapping[str, str]) -> None:
    """Configure both framework objects EvoClaw built for one run: the one that
    starts the container and the one that runs the agent in it.

    Both install exactly this Claude Code version: EvoClaw's single-milestone
    runner never sets one, so each container would get whatever the installer
    gives that day. An exact version also sets DISABLE_AUTOUPDATER=1.

    Only the agent runner gets the token, for its `docker exec` of the agent's
    run and resume: on `docker run` Docker would store the value in the
    container's config, where `docker inspect` shows it. Nothing the container
    setup runs needs the login (the init script installs the CLI and copies
    files; `claude --version` needs none).
    """
    for framework in (runner.container_setup._framework, runner.agent_runner._framework):
        framework._agent_version = exact_version(version)
    pass_token(runner.agent_runner._framework, env)


def parse_args(argv: list[str], env: Mapping[str, str], home: Path) -> argparse.Namespace:
    """The build's settings from the command line; stops if no login is found."""
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--evoclaw", type=Path, required=True, help="EvoClaw clone (its harness/ is imported)")
    p.add_argument("--data", type=Path, required=True, help="the ripgrep directory of SWE-Milestone-data")
    p.add_argument("--milestone", required=True)
    p.add_argument("--arm", choices=["bare", "workflow"], required=True)
    p.add_argument("--rep", type=int, default=1)
    p.add_argument("--out", type=Path, required=True)
    p.add_argument("--model", default="opus", help="the agent's model, the same in both arms")
    p.add_argument("--effort", default=None, help="the agent's effort, the same in both arms")
    p.add_argument("--owner-model", default="sonnet")
    p.add_argument("--max-owner-messages", type=int, default=10)
    p.add_argument("--timeout-hours", type=float, default=3.0, help="per agent turn")
    p.add_argument("--cpus", type=int, default=max(1, (os.cpu_count() or 2) - 1))
    p.add_argument("--version", default="v1.0.2", help="EvoClaw data and image version")
    p.add_argument("--agent-version", type=exact_version, default=AGENT_VERSION,
                   help="the agent's exact Claude Code version, the same in both arms")
    args = p.parse_args(argv)
    problem = login_problem(env, home)
    if problem:
        p.error(problem)
    return args


def take_over_agent(runner, args: argparse.Namespace, env: Mapping[str, str], out: Path, owner,
                    host_claude_version: str) -> None:
    """Configure EvoClaw's runner for this build and put the simulated owner's
    conversation in place of its one-shot agent call."""
    configure_runner(runner, args.agent_version, env)
    agent = OwnerDrivenAgent(
        runner.agent_runner, container=runner.container_name, arm=args.arm,
        milestone=args.milestone, out=out, owner=owner,
        max_owner_messages=args.max_owner_messages, agent_version=args.agent_version)
    agent.settings = dict(
        rep=args.rep, model=args.model, effort=args.effort, owner_model=args.owner_model,
        max_owner_messages=args.max_owner_messages, agent_version=args.agent_version,
        host_claude_version=host_claude_version, evoclaw_version=args.version)
    runner.agent_runner = agent


def main() -> None:
    args = parse_args(sys.argv[1:], os.environ, Path.home())
    out = args.out / args.milestone / f"{args.arm}-{args.rep}"
    if (out / "exchange.json").exists():
        sys.exit(f"{out} already has a build; use a new --rep")
    out.mkdir(parents=True, exist_ok=True)
    workspace = workspace_copy(args.data.resolve(), args.out.resolve(), args.cpus)
    image = build_tools_image(args.milestone, args.version)
    srs = workspace / "srs" / args.milestone / "SRS.md"

    sys.path.insert(0, str(args.evoclaw.resolve()))
    os.chdir(args.evoclaw.resolve())
    from harness.e2e.run_milestone import MilestoneRunner  # type: ignore

    meta = json.loads((workspace / "metadata.json").read_text())
    runner = MilestoneRunner(
        workspace_root=workspace, milestone_id=args.milestone, srs_path=srs,
        output_dir=out / "evoclaw", image_name=image, model=args.model,
        timeout_ms=int(args.timeout_hours * 3600_000), force=True,
        main_branch=meta.get("main_branch", "master"), reasoning_effort=args.effort,
        trial_name=f"{args.arm}-{args.rep}", max_retries=1)
    take_over_agent(runner, args, os.environ, out,
                    OwnerSession(srs.read_text(), args.owner_model, out),
                    sh(["claude", "--version"]).stdout.strip())
    try:
        result = runner.run()
    finally:  # also after a failed run: the agent may have run before it failed
        leaks = token_leaks(out, os.environ)
        for path in leaks:
            print(f"{TOKEN}'s value is in, or could not be checked in: {path}", file=sys.stderr)
    print(json.dumps({"out": str(out), "resolved": getattr(result, "resolved", None)}, indent=2))
    if leaks:
        sys.exit("delete or clean the files above before sharing anything from this build")


if __name__ == "__main__":
    main()
