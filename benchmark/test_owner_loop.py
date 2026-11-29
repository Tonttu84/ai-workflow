"""Tests of the owner loop. Run: python3 -m unittest discover -s benchmark"""

import json
import unittest

from owner_loop import (NEXT, OPENING, Turn, last_result, run_exchange,
                        turn_from_result, verdict)


def scripted(replies):
    """A stand-in session that answers from a list and records what it got."""
    got = []

    def call(text):
        got.append(text)
        return replies.pop(0)
    return call, got


class VerdictTest(unittest.TestCase):
    def test_done_and_stuck_alone_on_a_line(self):
        self.assertEqual(verdict("DONE"), "done")
        self.assertEqual(verdict("  STUCK \n"), "stuck")

    def test_a_word_inside_a_sentence_is_not_a_verdict(self):
        self.assertIsNone(verdict("Not DONE yet"))
        self.assertIsNone(verdict("DONE\nbut one more thing"))
        self.assertIsNone(verdict("done"))


class ExchangeTest(unittest.TestCase):
    def test_owner_opens_agent_answers_owner_accepts(self):
        owner, owner_got = scripted([Turn("Please add nested alternates.", cost_usd=0.01),
                                     Turn("DONE")])
        start, start_got = scripted([Turn("Implemented; tests pass.", cost_usd=0.5,
                                          input_tokens=100, output_tokens=20)])
        resume, resume_got = scripted([])
        ex = run_exchange(owner, start, resume)
        self.assertEqual(ex.status, "done")
        self.assertEqual(owner_got, [OPENING, NEXT.format(reply="Implemented; tests pass.")])
        self.assertEqual(start_got, ["Please add nested alternates."])
        self.assertEqual(resume_got, [])
        self.assertEqual(ex.owner_messages, 2)
        self.assertEqual(ex.owner_words, 4 + 1)
        self.assertEqual(ex.agent_turns, 1)
        self.assertAlmostEqual(ex.agent_cost_usd, 0.5)
        self.assertAlmostEqual(ex.owner_cost_usd, 0.01)
        self.assertEqual(ex.agent_input_tokens, 100)

    def test_later_messages_resume_the_agent_session(self):
        owner, _ = scripted([Turn("a"), Turn("b"), Turn("STUCK")])
        start, _ = scripted([Turn("1")])
        resume, resume_got = scripted([Turn("2")])
        ex = run_exchange(owner, start, resume)
        self.assertEqual(ex.status, "stuck")
        self.assertEqual(resume_got, ["b"])
        self.assertEqual(ex.owner_messages, 3)

    def test_the_cap_stops_the_exchange(self):
        owner, _ = scripted([Turn("x")] * 4)
        start, _ = scripted([Turn("y")])
        resume, _ = scripted([Turn("y")] * 3)
        ex = run_exchange(owner, start, resume, max_owner_messages=3)
        self.assertEqual(ex.status, "cap")
        self.assertEqual(ex.owner_messages, 3)
        self.assertEqual(ex.agent_turns, 3)

    def test_a_failed_agent_turn_ends_the_exchange(self):
        owner, _ = scripted([Turn("go")])
        start, _ = scripted([Turn("", ok=False)])
        ex = run_exchange(owner, start, lambda t: Turn("never"))
        self.assertEqual(ex.status, "agent_failed")

    def test_every_turn_is_logged(self):
        lines = []
        owner, _ = scripted([Turn("go"), Turn("DONE")])
        start, _ = scripted([Turn("ok")])
        run_exchange(owner, start, lambda t: Turn("never"), log_line=lines.append)
        self.assertEqual([l["who"] for l in lines], ["owner", "agent", "owner"])


class ResultParsingTest(unittest.TestCase):
    RESULT = {"type": "result", "is_error": False, "result": "All done.",
              "total_cost_usd": 1.25,
              "usage": {"input_tokens": 10, "cache_read_input_tokens": 90,
                        "cache_creation_input_tokens": 5, "output_tokens": 7}}

    def test_turn_from_result(self):
        t = turn_from_result(self.RESULT)
        self.assertEqual((t.text, t.ok, t.input_tokens, t.output_tokens), ("All done.", True, 105, 7))
        self.assertAlmostEqual(t.cost_usd, 1.25)

    def test_a_missing_or_failed_result_is_not_ok(self):
        self.assertFalse(turn_from_result(None).ok)
        self.assertFalse(turn_from_result(dict(self.RESULT, is_error=True)).ok)

    def test_last_result_skips_other_lines(self):
        log = "\n".join(["starting", json.dumps({"type": "result", "result": "first"}),
                         "=== RETRY ===", json.dumps({"type": "system"}),
                         json.dumps({"type": "result", "result": "second"}), "{broken"])
        self.assertEqual(last_result(log)["result"], "second")
        self.assertIsNone(last_result("no json here"))


if __name__ == "__main__":
    unittest.main()
