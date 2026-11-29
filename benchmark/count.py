#!/usr/bin/env python3
"""Counts the benchmark's builds into one table (docs/benchmark-plan.md).

Reads <runs>/<milestone>/<arm>-<rep>/exchange.json (from run_build.py) and
evoclaw/evaluation/evaluation_result.json (from EvoClaw's grader). Prints a
Markdown table, one row per build, then the totals per arm: counts, never
percentages (D96).

  python3 benchmark/count.py ~/benchmark-runs
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

COLUMNS = ["milestone", "arm", "rep", "status", "hidden", "broken", "clippy+",
           "owner msgs", "owner words", "agent turns", "agent tokens", "agent $"]


def grade(result: dict | None) -> dict:
    """Hidden tests passed of required, and existing tests broken."""
    if not result or result.get("infra_invalid"):
        return {"hidden_passed": None, "hidden_required": None, "broken": None}
    s = result.get("test_summary") or {}
    return {
        "hidden_passed": (s.get("fail_to_pass_achieved") or 0) + (s.get("none_to_pass_achieved") or 0),
        "hidden_required": (s.get("fail_to_pass_required") or 0) + (s.get("none_to_pass_required") or 0),
        "broken": (s.get("pass_to_pass_failed") or 0) + (s.get("pass_to_pass_missing") or 0),
    }


def build_row(build: Path) -> dict:
    ex = json.loads((build / "exchange.json").read_text())
    res_path = build / "evoclaw" / "evaluation" / "evaluation_result.json"
    result = json.loads(res_path.read_text()) if res_path.exists() else None
    before, after = ex.get("clippy_before"), ex.get("clippy_after")
    row = {
        "milestone": ex["milestone"], "arm": ex["arm"], "rep": ex.get("rep"),
        "status": ex["status"],
        "clippy_added": None if before is None or after is None else after - before,
        "owner_messages": ex["owner_messages"], "owner_words": ex["owner_words"],
        "agent_turns": ex["agent_turns"],
        "agent_tokens": ex["agent_input_tokens"] + ex["agent_output_tokens"],
        "agent_cost_usd": ex["agent_cost_usd"],
    }
    row.update(grade(result))
    return row


def cell(v) -> str:
    if v is None:
        return "n/a"
    if isinstance(v, float):
        return f"{v:.2f}"
    return str(v)


def table(rows: list[dict]) -> str:
    out = ["| " + " | ".join(COLUMNS) + " |", "|" + "---|" * len(COLUMNS)]
    for r in rows:
        hidden = "n/a" if r["hidden_passed"] is None else f"{r['hidden_passed']} of {r['hidden_required']}"
        out.append("| " + " | ".join([
            r["milestone"], r["arm"], cell(r["rep"]), r["status"], hidden, cell(r["broken"]),
            cell(r["clippy_added"]), cell(r["owner_messages"]), cell(r["owner_words"]),
            cell(r["agent_turns"]), cell(r["agent_tokens"]), cell(r["agent_cost_usd"])]) + " |")
    return "\n".join(out)


def totals(rows: list[dict]) -> str:
    out = []
    for arm in sorted({r["arm"] for r in rows}):
        rs = [r for r in rows if r["arm"] == arm]
        graded = [r for r in rs if r["hidden_passed"] is not None]
        out.append(
            f"- {arm}: {len(rs)} builds ({len(rs) - len(graded)} not graded); "
            f"hidden tests passed {sum(r['hidden_passed'] for r in graded)} of "
            f"{sum(r['hidden_required'] for r in graded)}; "
            f"existing tests broken {sum(r['broken'] for r in graded)}; "
            f"owner messages {sum(r['owner_messages'] for r in rs)}; "
            f"owner words {sum(r['owner_words'] for r in rs)}; "
            f"agent tokens {sum(r['agent_tokens'] for r in rs)}; "
            f"accepted (DONE) {sum(r['status'] == 'done' for r in rs)}")
    return "\n".join(out)


def collect(runs: Path) -> list[dict]:
    rows = [build_row(p.parent) for p in sorted(runs.glob("*/*/exchange.json"))]
    return sorted(rows, key=lambda r: (r["milestone"], r["arm"], r["rep"] or 0))


def main() -> None:
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    rows = collect(Path(sys.argv[1]))
    if not rows:
        sys.exit(f"no builds under {sys.argv[1]}")
    print(table(rows))
    print()
    print(totals(rows))


if __name__ == "__main__":
    main()
