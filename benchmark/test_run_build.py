"""Tests of run_build's set-up of EvoClaw's objects, with stand-ins for them.

Run: python3 -m unittest discover -s benchmark
"""

import argparse
import json
import subprocess
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

import run_build
from owner_loop import Turn
from run_build import (TOKEN, OwnerDrivenAgent, configure_runner, exact_version, found_version,
                       login_problem, parse_args, pass_token, take_over_agent, token_leaks)

FAKE = "fake-token-value"
PIN = "2.1.326"
BASE_ENV = ["-e", "ANTHROPIC_MODEL=opus", "-e", "CARGO_NET_OFFLINE=true"]


class StandInFramework:
    """Stands in for EvoClaw's ClaudeCodeFramework: only what run_build touches."""

    def __init__(self):
        self._agent_version = None

    def get_container_env_vars(self):
        return list(BASE_ENV)


def stand_in_runner(log_dir=None):
    """Stands in for EvoClaw's MilestoneRunner: its two framework objects."""
    return SimpleNamespace(container_name="c",
                           container_setup=SimpleNamespace(_framework=StandInFramework()),
                           agent_runner=SimpleNamespace(_framework=StandInFramework(),
                                                        log_dir=log_dir))


REQUIRED = ["--evoclaw", "e", "--data", "d", "--milestone", "m", "--arm", "bare", "--out", "o"]


class PassTokenTest(unittest.TestCase):
    def test_a_set_token_is_passed_by_name_only(self):
        fw = StandInFramework()
        pass_token(fw, {TOKEN: FAKE})
        args = fw.get_container_env_vars()
        self.assertEqual(args, BASE_ENV + ["-e", TOKEN])
        self.assertEqual(args.count(TOKEN), 1)
        self.assertFalse(any(FAKE in a for a in args))

    def test_passing_twice_still_names_the_token_once(self):
        fw = StandInFramework()
        pass_token(fw, {TOKEN: FAKE})
        pass_token(fw, {TOKEN: FAKE})
        self.assertEqual(fw.get_container_env_vars().count(TOKEN), 1)

    def test_an_unset_or_empty_token_leaves_the_env_args_alone(self):
        for env in ({}, {TOKEN: ""}):
            fw = StandInFramework()
            pass_token(fw, env)
            self.assertEqual(fw.get_container_env_vars(), BASE_ENV)


class ExactVersionTest(unittest.TestCase):
    def test_anything_but_an_exact_version_is_rejected_with_its_own_message(self):
        for bad in ("stable", "latest", "", "2.1", "v2.1.326", "2.1.326 ", "2.1.326-beta",
                    "2.1.326; rm -rf /"):
            with self.assertRaises(argparse.ArgumentTypeError, msg=bad) as caught:
                exact_version(bad)
            self.assertIn("x.y.z", str(caught.exception))

    def test_exact_version_returns_a_good_version_unchanged(self):
        self.assertEqual(exact_version(PIN), PIN)


class ConfigureRunnerTest(unittest.TestCase):
    def test_both_framework_objects_get_the_version(self):
        runner = stand_in_runner()
        configure_runner(runner, PIN, {TOKEN: FAKE})
        for fw in (runner.container_setup._framework, runner.agent_runner._framework):
            self.assertEqual(fw._agent_version, PIN)

    def test_only_the_agent_runner_gets_the_token(self):
        # docker run would store the value in the container's config, where
        # docker inspect shows it; docker exec does not.
        runner = stand_in_runner()
        configure_runner(runner, PIN, {TOKEN: FAKE})
        self.assertEqual(runner.agent_runner._framework.get_container_env_vars(),
                         BASE_ENV + ["-e", TOKEN])
        self.assertEqual(runner.container_setup._framework.get_container_env_vars(), BASE_ENV)

    def test_a_bad_version_configures_neither_object(self):
        runner = stand_in_runner()
        with self.assertRaises(argparse.ArgumentTypeError):
            configure_runner(runner, "latest", {TOKEN: FAKE})
        for fw in (runner.container_setup._framework, runner.agent_runner._framework):
            self.assertIsNone(fw._agent_version)
            self.assertEqual(fw.get_container_env_vars(), BASE_ENV)


class FoundVersionTest(unittest.TestCase):
    def test_the_pinned_version_is_returned(self):
        self.assertEqual(found_version("2.1.326 (Claude Code)\n", PIN), PIN)

    def test_another_version_is_rejected_naming_both(self):
        with self.assertRaises(ValueError) as caught:
            found_version("2.1.332 (Claude Code)\n", PIN)
        self.assertIn("2.1.332", str(caught.exception))
        self.assertIn(PIN, str(caught.exception))

    def test_no_output_or_output_without_a_version_is_rejected(self):
        for output in ("", "bash: line 1: claude: command not found\n", "Claude Code\n"):
            with self.assertRaises(ValueError, msg=output):
                found_version(output, PIN)


def container_answering(version_output: str, returncode: int = 0):
    """A stand-in for run_build.in_container: `claude --version` prints
    version_output; every other script succeeds with no output."""
    calls = []

    def run(container, script, **kw):
        calls.append(script)
        if script == "claude --version":
            if version_output is None:
                raise subprocess.TimeoutExpired(script, kw.get("timeout", 0))
            return subprocess.CompletedProcess([], returncode, version_output, "")
        return subprocess.CompletedProcess([], 0, "", "")
    return run, calls


class VersionCheckTest(unittest.TestCase):
    """OwnerDrivenAgent.run reads the agent's version in its container first."""

    def build(self, out, owner):
        return OwnerDrivenAgent(SimpleNamespace(log_dir=out), container="c", arm="bare",
                                milestone="m", owner=owner, out=Path(out), max_owner_messages=3,
                                agent_version=PIN)

    def test_a_wrong_missing_or_hung_cli_stops_the_build_before_the_owner_speaks(self):
        for output, code in (("2.1.332 (Claude Code)\n", 0), ("", 127), ("", 0), (None, 0)):
            owner_got = []
            container, calls = container_answering(output, code)
            with tempfile.TemporaryDirectory() as out, \
                    mock.patch.object(run_build, "in_container", container):
                with self.assertRaises(SystemExit, msg=repr(output)):
                    self.build(out, owner_got.append).run("EvoClaw's prompt")
                self.assertEqual(owner_got, [])
                self.assertEqual(calls, ["claude --version"])
                self.assertFalse((Path(out) / "exchange.json").exists())

    def test_the_pinned_cli_lets_the_build_run_and_is_recorded(self):
        container, calls = container_answering("2.1.326 (Claude Code)\n")
        with tempfile.TemporaryDirectory() as out, \
                mock.patch.object(run_build, "in_container", container):
            self.build(out, lambda text: Turn("STUCK")).run("EvoClaw's prompt")
            summary = json.loads((Path(out) / "exchange.json").read_text())
        self.assertEqual(calls[0], "claude --version")
        self.assertEqual(summary["agent_version_found"], PIN)
        self.assertEqual(summary["status"], "stuck")


class ParseArgsTest(unittest.TestCase):
    def test_the_pin_is_the_default_agent_version(self):
        with tempfile.TemporaryDirectory() as home:
            self.assertEqual(parse_args(REQUIRED, {TOKEN: FAKE}, Path(home)).agent_version, PIN)

    def test_no_login_stops_before_anything_starts(self):
        with tempfile.TemporaryDirectory() as home, \
                mock.patch("sys.stderr"):
            with self.assertRaises(SystemExit):
                parse_args(REQUIRED, {}, Path(home))

    def test_a_channel_is_refused_as_the_agent_version(self):
        with tempfile.TemporaryDirectory() as home, \
                mock.patch("sys.stderr"):
            with self.assertRaises(SystemExit):
                parse_args(REQUIRED + ["--agent-version", "stable"], {TOKEN: FAKE}, Path(home))


class TakeOverAgentTest(unittest.TestCase):
    """main()'s set-up of EvoClaw's runner, after parsing, with stand-ins."""

    def take_over(self, out, *extra):
        with tempfile.TemporaryDirectory() as home:
            args = parse_args(REQUIRED + list(extra), {TOKEN: FAKE}, Path(home))
        runner = stand_in_runner(log_dir=out)
        take_over_agent(runner, args, {TOKEN: FAKE}, Path(out), lambda text: Turn("STUCK"),
                        "2.1.330 (Claude Code)")
        return runner

    def test_the_runner_is_configured_and_the_owner_takes_the_agent_call(self):
        with tempfile.TemporaryDirectory() as out:
            runner = self.take_over(out)
        agent = runner.agent_runner
        self.assertIsInstance(agent, OwnerDrivenAgent)
        self.assertEqual(runner.container_setup._framework._agent_version, PIN)
        self.assertEqual(agent._framework._agent_version, PIN)
        self.assertEqual(agent._framework.get_container_env_vars(), BASE_ENV + ["-e", TOKEN])
        self.assertEqual(agent.settings["agent_version"], PIN)
        self.assertEqual(agent.settings["host_claude_version"], "2.1.330 (Claude Code)")

    def test_the_given_version_is_the_one_checked_and_recorded(self):
        container, _ = container_answering("2.1.332 (Claude Code)\n")
        with tempfile.TemporaryDirectory() as out, \
                mock.patch.object(run_build, "in_container", container):
            with self.assertRaises(SystemExit):
                self.take_over(out).agent_runner.run("EvoClaw's prompt")
            self.take_over(out, "--agent-version", "2.1.332").agent_runner.run("EvoClaw's prompt")
            summary = json.loads((Path(out) / "exchange.json").read_text())
        self.assertEqual(summary["agent_version"], "2.1.332")
        self.assertEqual(summary["agent_version_found"], "2.1.332")


class TokenLeaksTest(unittest.TestCase):
    def write(self, root, name, data: bytes):
        path = Path(root) / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        return path

    def test_every_file_holding_the_value_is_listed_and_no_other(self):
        with tempfile.TemporaryDirectory() as out:
            log = self.write(out, "evoclaw/log/trace.md", f"$ env\nPATH=/bin\n{TOKEN}={FAKE}\n".encode())
            tar = self.write(out, "evoclaw/evaluation/source_snapshot.tar",
                             b"\0\x01binary" + FAKE.encode() + b"\xff\0")
            self.write(out, "conversation.jsonl", b'{"who": "owner", "text": "DONE"}\n')
            self.write(out, "exchange.json", f'{{"note": "{TOKEN} was set"}}'.encode())
            self.assertEqual(sorted(token_leaks(Path(out), {TOKEN: FAKE})), sorted([log, tar]))

    def test_a_clean_output_has_no_leaks(self):
        with tempfile.TemporaryDirectory() as out:
            self.write(out, "a/b.txt", b"nothing here")
            self.assertEqual(token_leaks(Path(out), {TOKEN: FAKE}), [])

    def test_without_a_token_nothing_is_scanned(self):
        with tempfile.TemporaryDirectory() as out:
            self.write(out, "a.txt", FAKE.encode())
            for env in ({}, {TOKEN: ""}):
                self.assertEqual(token_leaks(Path(out), env), [])


class LoginProblemTest(unittest.TestCase):
    def test_a_token_or_a_credentials_file_is_enough(self):
        with tempfile.TemporaryDirectory() as home:
            self.assertIsNone(login_problem({TOKEN: FAKE}, Path(home)))
            creds = Path(home) / ".claude" / ".credentials.json"
            creds.parent.mkdir()
            creds.write_text("{}")
            self.assertIsNone(login_problem({}, Path(home)))

    def test_neither_is_a_problem_named_in_the_message(self):
        with tempfile.TemporaryDirectory() as home:
            problem = login_problem({TOKEN: ""}, Path(home))
            self.assertIn(TOKEN, problem)
            self.assertIn(".credentials.json", problem)


if __name__ == "__main__":
    unittest.main()
