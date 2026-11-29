# ripgrep

A line-oriented search tool that recursively searches directories for a regex pattern, written in Rust as a workspace of crates (`crates/`). This copy is a working checkout in a benchmark container: the owner asks for changes and reviews them by what they do.

## Shared rules

This project follows the owner's working agreements, loaded in every session through the user-level `CLAUDE.md` (`/opt/ai-workflow/rules/working-agreements.md`). The ai-workflow clone with its templates, briefs, hooks and scripts is at `/opt/ai-workflow`. This file holds only what is specific to this project and wins where it says so.

## Kind

**Solo**

- Commit to `main` once the local gate is green; fresh-agent review of every non-trivial change before the work is called done. With feature files, a feature's work stays on its branch until the trace, the review, the hardening and the owner's walkthrough; then the coordinator merges it into `main`. Tier 1.
- There is no remote: nothing is pushed. Where the rules say "push", stop at the commit on `main`.

## Stack

- Language and framework: Rust 1.88, a Cargo workspace (`Cargo.toml` at the root, crates under `crates/`).
- Data: none.
- Tests: `cargo test`; unit tests in `#[cfg(test)]` modules next to the code, integration tests in `tests/` and `crates/*/tests/`.
- Hosting: none.

## Commands

| Task | Command |
| --- | --- |
| Set up a fresh clone (installs the commit hook) | `git config core.hooksPath .githooks` |
| Build | `cargo build --workspace` |
| Unit and integration tests | `cargo test --workspace` |
| One crate's tests | `cargo test -p <crate>` |
| Lint and format | `cargo clippy --workspace --all-targets` and `cargo fmt --all -- --check` |
| Mutation testing of changed code (hardening) | `git diff main > /tmp/change.diff && cargo mutants --in-diff /tmp/change.diff` |
| Secret scan | none: the container has no network and the repository holds no secrets |
| The local gate | `cargo build --workspace && cargo test --workspace && cargo clippy --workspace --all-targets && cargo fmt --all -- --check` |

The container's network is closed except for the model's API: no `cargo install`, no new crates from crates.io beyond what `Cargo.lock` already holds.

## Domain rules

- Behaviour that users see (flags, output format, exit codes, error messages) changes only as the owner asks; anything else that changes is a regression. Checked by the existing test suite.
- Public APIs of the library crates (`globset`, `ignore`, `grep-*`) stay compatible unless the owner asks for a breaking change. Review checks it.

## Features

**Used**

- Feature files: `docs/features/<feature>.md`, one per feature, from the ai-workflow `templates/feature.md`.
- An entry point here means: a command-line invocation of `rg`, or a public function or builder method of a library crate.
- Expected outcomes are checked in: the command's output and exit code, or the function's return value, by `cargo test`.
- Traceability: **light** (`.ai-workflow/check-trace-links.sh` if installed; otherwise each item's Test cell names its test).
- Agent UI runs: **none**.
- Third-party services in tests: none.

## Layout

- `crates/core/`: the `rg` binary: flags (`crates/core/flags/`), search orchestration (`search.rs`), messages.
- `crates/cli/`, `crates/globset/`, `crates/grep/`, `crates/ignore/`, `crates/matcher/`, `crates/pcre2/`, `crates/printer/`, `crates/regex/`, `crates/searcher/`: the library crates.
- `tests/`: integration tests of the `rg` binary.

Records under `docs/`: `decisions.md` (the decision log), `escapes.md`, `features/` (feature files). Create them when first needed.

## Quirks

- A full `cargo test --workspace` takes minutes; run one crate's tests while iterating and the whole suite before calling work done.
- The owner never reads code. Show what a change does: commands and their output, or a test's inputs and results.
