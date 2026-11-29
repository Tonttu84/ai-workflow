"""The simulated owner's conversation with the coding agent (D188).

Pure logic, with no Docker or EvoClaw import, so it can be tested with
stand-ins: the owner and the agent are callables passed in.

- owner(text) -> Turn: one message to the owner session, its reply back.
- agent_start(text) -> Turn and agent_resume(text) -> Turn: one turn of
  the coding agent, its final message back.

The owner opens, the agent answers, and so on until the owner says DONE or
STUCK, or has sent max_owner_messages messages. Every owner message counts
as human work, approvals included.
"""

from __future__ import annotations

import json
from dataclasses import dataclass, field, asdict
from typing import Callable, Optional

OPENING = "The coding agent is ready in the project. Write your first message to it."
NEXT = "The coding agent replied:\n\n{reply}\n\nWrite your next message to it."


@dataclass
class Turn:
    text: str
    ok: bool = True
    cost_usd: float = 0.0
    input_tokens: int = 0
    output_tokens: int = 0
    raw: dict = field(default_factory=dict)


@dataclass
class Exchange:
    status: str = "running"  # done | stuck | cap | agent_failed | owner_failed
    owner_messages: int = 0
    owner_words: int = 0
    agent_turns: int = 0
    agent_cost_usd: float = 0.0
    agent_input_tokens: int = 0
    agent_output_tokens: int = 0
    owner_cost_usd: float = 0.0
    log: list = field(default_factory=list)

    def to_json(self) -> str:
        return json.dumps(asdict(self), indent=2)


def verdict(text: str) -> Optional[str]:
    """DONE or STUCK when the owner's message is that word alone on a line."""
    lines = {line.strip() for line in text.splitlines()}
    for word in ("DONE", "STUCK"):
        if word in lines and len([l for l in lines if l]) == 1:
            return word.lower()
    return None


def run_exchange(
    owner: Callable[[str], Turn],
    agent_start: Callable[[str], Turn],
    agent_resume: Callable[[str], Turn],
    max_owner_messages: int = 10,
    log_line: Callable[[dict], None] = lambda entry: None,
) -> Exchange:
    ex = Exchange()

    def record(who: str, turn: Turn) -> None:
        entry = {"who": who, "text": turn.text, "ok": turn.ok, "cost_usd": turn.cost_usd,
                 "input_tokens": turn.input_tokens, "output_tokens": turn.output_tokens}
        ex.log.append(entry)
        log_line(entry)

    to_owner = OPENING
    first = True
    while True:
        said = owner(to_owner)
        ex.owner_cost_usd += said.cost_usd
        record("owner", said)
        if not said.ok:
            ex.status = "owner_failed"
            return ex
        end = verdict(said.text)
        if end:
            ex.owner_messages += 1  # accepting or giving up is the owner's work too
            ex.owner_words += 1
            ex.status = end
            return ex
        if ex.owner_messages >= max_owner_messages:
            ex.status = "cap"
            return ex
        ex.owner_messages += 1
        ex.owner_words += len(said.text.split())
        reply = agent_start(said.text) if first else agent_resume(said.text)
        first = False
        ex.agent_turns += 1
        ex.agent_cost_usd += reply.cost_usd
        ex.agent_input_tokens += reply.input_tokens
        ex.agent_output_tokens += reply.output_tokens
        record("agent", reply)
        if not reply.ok:
            ex.status = "agent_failed"
            return ex
        to_owner = NEXT.format(reply=reply.text)


def turn_from_result(result: Optional[dict]) -> Turn:
    """A Turn from Claude Code's `--output-format json` result object."""
    if not result:
        return Turn(text="", ok=False)
    usage = result.get("usage") or {}
    return Turn(
        text=result.get("result") or "",
        ok=not result.get("is_error", False),
        cost_usd=float(result.get("total_cost_usd") or 0.0),
        input_tokens=int(usage.get("input_tokens") or 0)
        + int(usage.get("cache_read_input_tokens") or 0)
        + int(usage.get("cache_creation_input_tokens") or 0),
        output_tokens=int(usage.get("output_tokens") or 0),
        raw=result,
    )


def last_result(text: str) -> Optional[dict]:
    """The last `"type": "result"` JSON object in a Claude Code stdout log."""
    found = None
    for line in text.splitlines():
        line = line.strip()
        if not line.startswith("{"):
            continue
        try:
            obj = json.loads(line)
        except ValueError:
            continue
        if isinstance(obj, dict) and obj.get("type") == "result":
            found = obj
    return found
