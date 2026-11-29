"""Tests of run_build's set-up of EvoClaw's objects, with stand-ins for them.

Run: python3 -m unittest discover -s benchmark
"""

import argparse
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace

from run_build import (TOKEN, OwnerDrivenAgent, configure_runner, exact_version,
                       login_problem, pass_token)

FAKE = "fake-token-value"
PIN = "2.1.326"
BASE_ENV = ["-e", "ANTHROPIC_MODEL=opus", "-e", "CARGO_NET_OFFLINE=true"]


class StandInFramework:
    """Stands in for EvoClaw's ClaudeCodeFramework: only what run_build touches."""

    def __init__(self):
        self._agent_version = None

    def get_container_env_vars(self):
        return list(BASE_ENV)


def stand_in_runner():
    return SimpleNamespace(container_setup=SimpleNamespace(_framework=StandInFramework()),
                           agent_runner=SimpleNamespace(_framework=StandInFramework()))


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


class VersionCheckTest(unittest.TestCase):
    def test_a_wrong_version_in_the_container_stops_the_build_before_the_owner_speaks(self):
        owner_got = []

        def wrong_version():
            raise RuntimeError("claude-code version mismatch: requested '2.1.326', found '2.1.332'")
        with tempfile.TemporaryDirectory() as out:
            agent = OwnerDrivenAgent(SimpleNamespace(), container="c", arm="bare", milestone="m",
                                     owner=owner_got.append, out=Path(out), max_owner_messages=3,
                                     check_version=wrong_version)
            with self.assertRaises(SystemExit) as stop:
                agent.run("EvoClaw's prompt")
            self.assertIn("2.1.332", str(stop.exception.code))
            self.assertEqual(owner_got, [])
            self.assertFalse((Path(out) / "exchange.json").exists())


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
