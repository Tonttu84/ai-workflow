"""Tests of the counting script. Run: python3 -m unittest discover -s benchmark"""

import json
import tempfile
import unittest
from pathlib import Path

from count import collect, grade, table, totals


def write_build(root, milestone, arm, rep, *, status="done", owner_messages=3, clippy=(5, 6),
                summary=None, infra_invalid=False):
    build = Path(root) / milestone / f"{arm}-{rep}"
    (build / "evoclaw" / "evaluation").mkdir(parents=True)
    (build / "exchange.json").write_text(json.dumps({
        "milestone": milestone, "arm": arm, "rep": rep, "status": status,
        "owner_messages": owner_messages, "owner_words": 10 * owner_messages, "agent_turns": 2,
        "agent_input_tokens": 1000, "agent_output_tokens": 50, "agent_cost_usd": 1.5,
        "clippy_before": clippy[0], "clippy_after": clippy[1]}))
    if summary is not None:
        (build / "evoclaw" / "evaluation" / "evaluation_result.json").write_text(json.dumps(
            {"infra_invalid": infra_invalid, "test_summary": summary}))


SUMMARY = {"fail_to_pass_required": 9, "fail_to_pass_achieved": 7,
           "none_to_pass_required": 1, "none_to_pass_achieved": 1,
           "pass_to_pass_failed": 2, "pass_to_pass_missing": 1}


class GradeTest(unittest.TestCase):
    def test_hidden_counts_fail_and_none_to_pass_broken_counts_failed_and_missing(self):
        self.assertEqual(grade({"test_summary": SUMMARY}),
                         {"hidden_passed": 8, "hidden_required": 10, "broken": 3})

    def test_an_invalid_or_missing_grade_is_not_counted(self):
        self.assertIsNone(grade(None)["hidden_passed"])
        self.assertIsNone(grade({"infra_invalid": True, "test_summary": SUMMARY})["hidden_passed"])


class CollectTest(unittest.TestCase):
    def test_rows_and_totals_per_arm(self):
        with tempfile.TemporaryDirectory() as d:
            write_build(d, "m1", "bare", 1, summary=SUMMARY, owner_messages=2)
            write_build(d, "m1", "workflow", 1, summary=dict(SUMMARY, fail_to_pass_achieved=9,
                                                             pass_to_pass_failed=0,
                                                             pass_to_pass_missing=0),
                        owner_messages=5)
            write_build(d, "m2", "bare", 1, status="cap", summary=None, clippy=(None, 3))
            rows = collect(Path(d))
        self.assertEqual([(r["milestone"], r["arm"]) for r in rows],
                         [("m1", "bare"), ("m1", "workflow"), ("m2", "bare")])
        self.assertEqual(rows[0]["clippy_added"], 1)
        self.assertIsNone(rows[2]["clippy_added"])
        t = table(rows)
        self.assertIn("| m1 | bare | 1 | done | 8 of 10 | 3 | 1 | 2 |", t)
        self.assertIn("| m2 | bare | 1 | cap | n/a | n/a | n/a |", t)
        s = totals(rows)
        self.assertIn("- bare: 2 builds (1 not graded); hidden tests passed 8 of 10; "
                      "existing tests broken 3; owner messages 5;", s)
        self.assertIn("- workflow: 1 builds (0 not graded); hidden tests passed 10 of 10; "
                      "existing tests broken 0; owner messages 5;", s)
        self.assertNotIn("%", t + s)


if __name__ == "__main__":
    unittest.main()
