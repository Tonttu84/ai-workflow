#!/usr/bin/env python3
"""Checks EvoClaw's grader on one milestone before any agent runs.

Grades two snapshots taken from the milestone image itself:
- end: ripgrep's real change. Every hidden test must pass and no existing
  test may break, or the grader cannot be trusted on this milestone.
- start: the code before the change. The hidden tests must fail, or they
  do not measure the change.

  python3 benchmark/check_grader.py --evoclaw ~/EvoClaw \
      --data ~/SWE-Milestone-data/BurntSushi_ripgrep_14.1.1_15.0.0 \
      --milestone milestone_seed_5f5da48_1_sub-01 --out ~/benchmark-runs
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from count import grade  # noqa: E402
from run_build import REPO, workspace_copy  # noqa: E402


def snapshot(image: str, ref: str, dest: Path) -> None:
    with dest.open("wb") as f:
        subprocess.run(["docker", "run", "--rm", "--entrypoint", "bash", image, "-c",
                        f"cd /testbed && git archive --format=tar {ref} crates Cargo.toml Cargo.lock"],
                       stdout=f, check=True)


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--evoclaw", type=Path, required=True)
    p.add_argument("--data", type=Path, required=True)
    p.add_argument("--milestone", required=True)
    p.add_argument("--out", type=Path, required=True)
    p.add_argument("--cpus", type=int, default=max(1, (os.cpu_count() or 2) - 1))
    p.add_argument("--version", default="v1.0.2")
    args = p.parse_args()

    m = args.milestone
    out = (args.out / "grader-check" / m).resolve()
    out.mkdir(parents=True, exist_ok=True)
    workspace = workspace_copy(args.data.resolve(), args.out.resolve(), args.cpus)
    image = f"swe-milestone/{REPO}__{m}:{args.version}"
    results = {}
    for name, ref in (("end", f"milestone-{m}-end"), ("start", f"milestone-{m}-start-old")):
        tar = out / f"{name}.tar"
        snapshot(image, ref, tar)
        result = out / f"{name}.json"
        subprocess.run([sys.executable, "-m", "harness.e2e.evaluator", "--workspace-root", str(workspace),
                        "--milestone-id", m, "--patch-file", str(tar),
                        "--baseline-classification",
                        str(workspace / "test_results" / m / f"{m}_classification.json"),
                        "--output", str(result), "--allow-legacy-snapshot"],
                       cwd=args.evoclaw.resolve())
        results[name] = grade(json.loads(result.read_text()) if result.exists() else None)
        print(name, results[name])

    end, start = results["end"], results["start"]
    ok = (end["hidden_passed"] is not None and end["hidden_passed"] == end["hidden_required"]
          and end["broken"] == 0
          # The old code may not even compile against the new tests: an
          # ungraded start also means the hidden tests do not pass on it.
          and (start["hidden_passed"] is None or start["hidden_passed"] < start["hidden_required"]))
    print("grader check:", "PASSED" if ok else "FAILED", f"(details under {out})")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
