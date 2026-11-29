"""Tests of run_build's set-up of EvoClaw's objects, with stand-ins for them.

Run: python3 -m unittest discover -s benchmark
"""

import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace

from run_build import TOKEN, configure_runner, login_problem, pass_token

FAKE = "fake-token-value"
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


class ConfigureRunnerTest(unittest.TestCase):
    def test_both_framework_objects_get_the_token(self):
        runner = stand_in_runner()
        configure_runner(runner, {TOKEN: FAKE})
        for fw in (runner.container_setup._framework, runner.agent_runner._framework):
            self.assertEqual(fw.get_container_env_vars(), BASE_ENV + ["-e", TOKEN])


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
