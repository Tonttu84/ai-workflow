#!/usr/bin/env bash
# Tests for the rules file and the docs that point into this repo: every
# templates/, hooks/, scripts/, rules/ or skills/ file they name exists,
# the always-loaded rules stay under a word cap and point to the setup
# file and the local skills, and the function limits template has the
# agreed values.
set -u
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"
make_tmp

RULES="$ROOT/rules/working-agreements.md"
SETUP="$ROOT/rules/setup.md"

# named_paths <file...>: every templates/, hooks/, scripts/, rules/ or
# skills/<file> named in them, one per line (a bare "templates/" names the
# folder, not a file)
named_paths() {
  grep -ohE '(^|[^A-Za-z0-9_./-])(templates|hooks|scripts|rules|skills)/[A-Za-z0-9._-]*[A-Za-z0-9]' "$@" |
    sed -E 's/^[^a-z]//' | sort -u
}
# all_exist <root> <file...>: every path named in the files exists under root
all_exist() {
  local root=$1 p missing=0
  shift
  while IFS= read -r p; do
    [ -e "$root/$p" ] || { printf '  missing: %s\n' "$p" >&2; missing=1; }
  done < <(named_paths "$@")
  [ "$missing" -eq 0 ]
}

check "the rules name some templates" test "$(named_paths "$RULES" | grep -c '^templates/')" -ge 5
check "every template, hook and script the rules name exists" all_exist "$ROOT" "$RULES"
check "every template, hook and script the readme names exists" all_exist "$ROOT" "$ROOT/README.md"
check "every template, hook and script the templates name exists" all_exist "$ROOT" "$ROOT"/templates/*.md
check "the setup file exists" test -f "$SETUP"
check "every template, hook and script the setup file names exists" all_exist "$ROOT" "$SETUP"
# SC2016: the backticks are Markdown, written as text.
# shellcheck disable=SC2016
printf 'See `templates/no-such-brief.md`.\n' > "$TMP/broken.md"
refute "a missing template is noticed" all_exist "$ROOT" "$TMP/broken.md" 2> /dev/null
# shellcheck disable=SC2016
printf 'Run `scripts/no-such-check.sh`.\n' > "$TMP/broken-script.md"
refute "a missing script is noticed" all_exist "$ROOT" "$TMP/broken-script.md" 2> /dev/null
# shellcheck disable=SC2016
printf 'Read `rules/no-such-file.md`.\n' > "$TMP/broken-rules.md"
refute "a missing rules file is noticed" all_exist "$ROOT" "$TMP/broken-rules.md" 2> /dev/null

# --- the always-loaded rules send the coordinator to the skills and an
# agent setting up a project to rules/setup.md (D88)
skills_list=$(local_skills)
for name in coordinating researching verifying-features; do
  check "$name is a local skill" grep -qxF "$name" <<< "$skills_list"
done
for name in $skills_list; do
  check "every file the $name skill names exists" all_exist "$ROOT" "$ROOT/skills/$name/SKILL.md"
  # shellcheck disable=SC2016
  check "the rules trigger the $name skill" grep -qF "\`$name\` skill" "$RULES"
done
# shellcheck disable=SC2016
check "the rules point to the setup file" grep -qF '`rules/setup.md`' "$RULES"
# Every brief a subagent may be handed is named in the rules it loads.
for brief in "$ROOT"/templates/*-brief.md; do
  check "the rules name templates/${brief##*/}" grep -qF "templates/${brief##*/}" "$RULES"
done
# What binds a subagent stays in the always-loaded rules: nothing it needs
# may live only in a skill.
# shellcheck disable=SC2016
for text in '--no-verify' 'Never weaken, skip or delete a test' 'deterministic check' \
  '`instruction`' '`preference`' '`idea`' 'twice' '<project>/credentials/' \
  'Locked tests' 'Refs:' 'never push without asking'; do
  check "the rules keep $text" grep -qF -- "$text" "$RULES"
done

# --- the rules load into every session, so their size is capped: raising
# the cap is a decision, not a side effect of an edit (D89)
cap=2000
under_cap() { [ "$(wc -w < "$1")" -le "$cap" ]; }
check "the rules file stays under $cap words" under_cap "$RULES"
{ cat "$RULES"; yes word | head -n "$cap"; } > "$TMP/long.md"
refute "a rules file over the cap is noticed" under_cap "$TMP/long.md"

# --- function-limits.md: every stack gets the agreed starting values
LIMITS="$ROOT/templates/function-limits.md"
# sets <file> <text>: the text is in the file and the number it ends with
# is whole there (not followed by another digit or a decimal point)
sets() {
  awk -v t="$2" '
    { i = index($0, t) }
    i && substr($0, i + length(t), 1) !~ /[0-9.]/ { found = 1 }
    END { exit !found }
  ' "$1"
}
for line in "'sonarjs/cognitive-complexity': ['warn', 15]" "complexity: ['warn', 15]" \
  "'max-lines-per-function': ['warn', { max: 60" "'max-params': ['warn', 5]" "'max-depth': ['warn', 3]" \
  'max-complexity = 15' 'max-args = 5' \
  'cognitive-complexity-threshold = 15' 'too-many-lines-threshold = 60' \
  'too-many-arguments-threshold = 5' 'excessive-nesting-threshold = 5' \
  'lizard -C 15 -L 60 -a 5' \
  '"complexity": ["warn", { "max": 15 }]' '"max-lines-per-function": ["warn", { "max": 60' \
  '"max-params": ["warn", { "max": 5 }]' '"max-depth": ["warn", { "max": 3 }]' \
  'lizard -l GDScript -C 15 -L 60 -a 5'; do
  check "function-limits.md sets $line" sets "$LIMITS" "$line"
done
# A gate with --max-warnings 0 keeps the limits in a report-only command,
# and a report-only Lizard run accepts its exit status 1 (warnings found)
# but not a missing tool.
# SC2016: $$? is Makefile text, matched literally.
# shellcheck disable=SC2016
for text in '"lint:limits": "eslint -c eslint.limits.config.mjs ."' 'limits:' \
  '|| [ $$? -eq 1 ]' 'uvx lizard' 'python -m pip install --user lizard'; do
  check "function-limits.md has $text" grep -qF -- "$text" "$LIMITS"
done
sed 's/^max-args = 5 /max-args = 50/' "$LIMITS" > "$TMP/limits-50.md"
check "the drifted copy differs" test -n "$(diff "$LIMITS" "$TMP/limits-50.md")"
refute "a drifted value (5 to 50) is noticed" sets "$TMP/limits-50.md" 'max-args = 5'
# clang-tidy: each threshold key is followed by the agreed value
tidy_value() { grep -A1 -F -- "key: $1" "$LIMITS" | sed -n 's/^ *value: //p'; }
check "clang-tidy: 60 lines" test "$(tidy_value readability-function-size.LineThreshold)" = 60
check "clang-tidy: 5 parameters" test "$(tidy_value readability-function-size.ParameterThreshold)" = 5
check "clang-tidy: nesting 4 (the body is level 1)" test "$(tidy_value readability-function-size.NestingThreshold)" = 4
check "clang-tidy: cognitive 15" test "$(tidy_value readability-function-cognitive-complexity.Threshold)" = 15
check "the review brief checks over-splitting" grep -q 'single-use helper' "$ROOT/templates/review-brief.md"

# --- the data template is reached from the kickoff, the readme and setup
for f in templates/kickoff.md README.md rules/setup.md; do
  check "$f points to the data and ML template" grep -qF 'templates/data-science.md' "$ROOT/$f"
done
# Its pointer line names the public URL: collaborators may have no clone.
DATA="$ROOT/templates/data-science.md"
check "the data template's pointer line names its GitHub URL" \
  grep -qF '"Data and ML rules: https://github.com/Tonttu84/ai-workflow/blob/main/templates/data-science.md"' "$DATA"
for text in GroupKFold StratifiedGroupKFold 'bootstrap by group' Bland ICC MDC 'counts as fitting'; do
  check "the data template covers $text" grep -qF -- "$text" "$DATA"
done

# --- the migration steps carry the lessons of the migrations; they moved
# from the readme to rules/setup.md, the agents' procedure (D88)
# section <file> <heading>: that "## " section, up to the next one
section() { awk -v h="## $2" '$0 == h { on = 1; print; next } on && /^## / { exit } on' "$1"; }
in_migration_steps() { section "$SETUP" 'Migrating an existing project' | grep -qF -- "$1"; }
for text in 'git fetch origin' 'origin/<default branch>' 'identity' 'git ls-files -s .githooks' \
  '100755' 'COMMIT_CHECK_SINCE' "owner's decision" 'showcase'; do
  check "the migration steps mention $text" in_migration_steps "$text"
done
check "the migration steps stop at the next section" \
  test "$(section "$SETUP" 'Migrating an existing project' | grep -c '^## ')" -eq 1
# shellcheck disable=SC2016
check "the readme points to the setup file" grep -qF 'rules/setup.md' "$ROOT/README.md"

# --- rules/setup.md holds the kickoff and the repository settings
# shellcheck disable=SC2016
for text in 'templates/kickoff.md' 'before any code' 'Rust first' 'pyright' 'hooks/install.sh' \
  'templates/commit-check.yml' 'ruleset' '-F allow_squash_merge=false -F allow_rebase_merge=false' \
  'templates/dependabot.yml' 'security updates' 'refs/pull/' 'templates/escapes.md' \
  'templates/function-limits.md' '<project>/credentials/'; do
  check "the setup file mentions $text" grep -qF -- "$text" "$SETUP"
done

# --- fixes from the rules review of 2026-11-16
# The coordinator's delegation rule fires when it is about to edit code
# (D84), so it stays in the always-loaded rules; a skill that is not
# installed is read from the clone; a feature in a solo project ships
# from its branch (D98); the private repo holds research and metrics
# (D86); the author may dispute a finding (D79).
# shellcheck disable=SC2016
for text in 'Delegate all coding except trivial edits' 'skills/<name>/SKILL.md' \
  '.ai-workflow/' 'stays on its branch' 'research and metrics' \
  'disputes a finding with evidence' 'the approvals below'; do
  check "the rules say $text" grep -qF -- "$text" "$RULES"
done
# Paths in the rules are the clone's only where the rules and the
# ai-workflow skills and templates name them: a project has its own scripts/.
# SC2016: the backticks are Markdown in the rules, matched literally.
# shellcheck disable=SC2016
refute "the rules do not claim every scripts/ path for the clone" \
  grep -qF 'Paths under `templates/`, `hooks/`, `scripts/`' "$RULES"

# Tier 2 is a bonus everywhere, never something a project "runs" (D59, D99).
tier2_is_a_bonus() { # every file naming tier 2 calls it a bonus
  local f bad=0
  for f in "$@"; do
    grep -qi 'tier 2' "$f" || continue
    grep -qi 'bonus' "$f" || { printf '  %s: tier 2 without "bonus"\n' "$f" >&2; bad=1; }
    if grep -i 'tier' "$f" | grep -qiE 'runs? (tier 1 and tier 2|both)'; then
      printf '  %s: says tier 2 runs\n' "$f" >&2
      bad=1
    fi
  done
  [ "$bad" -eq 0 ]
}
check "tier 2 is a bonus wherever it is named" tier2_is_a_bonus "$RULES" "$SETUP" \
  "$ROOT/README.md" "$ROOT"/templates/*.md "$ROOT"/skills/*/SKILL.md
printf 'Tier 2 is a bonus. Showcase projects run tier 1 and tier 2.\n' > "$TMP/tier2.md"
refute "a file that says tier 2 runs is noticed" tier2_is_a_bonus "$TMP/tier2.md" 2> /dev/null
# OpenFastTrace is learned now in a showcase project (D91): an agent
# planning a showcase project reads that.
for f in rules/setup.md templates/AGENTS.md skills/verifying-features/SKILL.md; do
  check "$f says OpenFastTrace is learned in a showcase project (D91)" grep -qF 'D91' "$ROOT/$f"
done

# The gate scripts are copied into the project (install.sh --gate), and
# the setup, the skill and the readme say so (D101).
VF="$ROOT/skills/verifying-features/SKILL.md"
for text in 'install.sh --gate' '.ai-workflow/' 'feature-checks.conf'; do
  check "the setup file mentions $text" grep -qF -- "$text" "$SETUP"
done
check "the skill runs .ai-workflow/check-features.sh" grep -qF '.ai-workflow/check-features.sh' "$VF"
for text in '--gate' 'check-features.sh' 'feature-tables.awk' 'junit-cases.awk'; do
  check "the readme mentions $text" grep -qF -- "$text" "$ROOT/README.md"
done
# Scheduled mutation CI is deferred, not implied to exist (D75, D100).
for f in "$VF" "$SETUP"; do
  check "${f#"$ROOT"/} says scheduled mutation CI is deferred (D100)" grep -qF 'D100' "$f"
done
# A feature's work reaches main only after its walkthrough (D98).
check "the skill keeps a feature on its branch until the walkthrough" grep -qF 'D98' "$VF"

# Planted-bug results have a file and a table (D80, D96, D102).
CANARY="$ROOT/templates/review-canary.md"
check "the review-canary template exists" test -f "$CANARY"
check "its table has the agreed columns" \
  grep -qxF '| Date | Change | Planted bug | Caught | Reviewer model and effort |' "$CANARY"
for f in templates/review-brief.md skills/coordinating/SKILL.md "${VF#"$ROOT"/}"; do
  check "$f names <project>/metrics/review-canary.md" grep -qF '<project>/metrics/review-canary.md' "$ROOT/$f"
done
check "the review brief caps the reruns after a miss" grep -qF 'at most one rerun' "$ROOT/templates/review-brief.md"

# Subagents do see user-level skills: the readme no longer says otherwise.
refute "the skills readme no longer calls subagent skills unverified" \
  grep -qF 'was not verified' "$ROOT/skills/README.md"

# --- fixes from the second docs review of 2026-11-17
COORD="$ROOT/skills/coordinating/SKILL.md"
AGENTS_T="$ROOT/templates/AGENTS.md"
HARDEN="$ROOT/templates/hardening-brief.md"
DOCS=("$RULES" "$SETUP" "$ROOT/README.md" "$ROOT"/templates/*.md "$ROOT"/skills/*/SKILL.md "$ROOT/hooks/install.sh")
# The feature checks and the walkthrough check act only on pushes to main;
# a feature branch may be pushed for backup and review fixes (D114).
# shellcheck disable=SC2016
check "the rules run the feature checks before a push to main" grep -qF 'before a push to `main`' "$RULES"
for f in "$RULES" "$VF"; do
  refute "${f#"$ROOT"/} no longer says 'for backup at any time'" grep -qF 'for backup at any time' "$f"
done
refute "the skill's push gate is not 'on every push'" grep -qF '## The push gate, on every push' "$VF"
check "the setup file says how to record the default branch" grep -qF 'git remote set-head origin --auto' "$SETUP"
# A feature branch starts at the feature file; a change to an item is
# feature work; hardening holds the merge (findings 3, 4, 5).
check "the skill's branch starts at the feature file" grep -qF 'from the feature file to the walkthrough' "$VF"
for f in "$VF" "$AGENTS_T"; do
  check "${f#"$ROOT"/} calls a change to an item feature work" grep -qF 'adds or revises a feature item is feature work' "$f"
done
for f in "$VF" "$COORD" "$HARDEN"; do
  check "${f#"$ROOT"/} says a pending skip holds the merge" grep -qF 'holds the merge' "$f"
done
refute "the hardening brief no longer runs after the feature has landed" grep -qF 'has landed' "$HARDEN"
refute "coordinating no longer hardens after a feature lands" grep -qF 'After each feature lands' "$COORD"
# OpenFastTrace is learned in one showcase project the owner chooses, and
# every project keeps the planted-bug record (finding 6, D117).
for f in "$SETUP" "$AGENTS_T" "$VF" "$COORD" "$ROOT/README.md"; do
  check "${f#"$ROOT"/} learns OpenFastTrace in one showcase project" grep -qF 'one showcase project' "$f"
done
refute "the skill no longer has every showcase project trace with OFT" \
  grep -qF 'A showcase project also traces with OpenFastTrace' "$VF"
for f in "$AGENTS_T" "$COORD"; do
  check "${f#"$ROOT"/} says every project keeps the planted-bug record" grep -qF 'every project keeps' "$f"
done
# --base is the branch the work merges into (finding 8).
no_pushed_to_base() { ! grep -nE 'the branch (pushed to|the push goes to)' "$@"; }
check "no doc gives --base as the branch pushed to" no_pushed_to_base "${DOCS[@]}"
for f in "$VF" "$AGENTS_T" "$ROOT/hooks/install.sh"; do
  check "${f#"$ROOT"/} says --base origin/main" grep -qF -- '--base origin/main' "$f"
done
# The reviewer writes its verdict to a file; the coordinator posts it
# (finding 9).
check "the rules have the reviewer write its verdict to a file" grep -qF 'writes its verdict to a file' "$RULES"
check "the review brief has the reviewer post nothing" grep -qF 'post nothing' "$ROOT/templates/review-brief.md"
refute "the review brief no longer has the reviewer post on the PR" \
  grep -qF 'Post it where the author will see it' "$ROOT/templates/review-brief.md"
# Casual research is the coordinator's own (finding 10, D64).
refute "coordinating no longer delegates a lookup without a brief" \
  grep -qF 'give a general-purpose agent the question' "$COORD"
# Setup creates the count file, turns on JUnit reports and fetches full
# history (finding 11).
for text in 'check-test-count.sh --help' 'JUnit' 'fetch-depth: 0' 'gh repo create'; do
  check "the setup file mentions $text" grep -qF -- "$text" "$SETUP"
done
# No claim that CI runs the gate scripts while no template does (finding 12).
for f in "$ROOT/README.md" "$ROOT/hooks/install.sh"; do
  refute "${f#"$ROOT"/} no longer says CI runs check-features.sh" grep -qiE 'gate, (its )?CI and every' "$f"
done
# The research reports name the rows they fed (finding 13).
for f in "$ROOT"/docs/research/*.md; do
  check "${f#"$ROOT"/} names the decision it fed" grep -qE '^Feeds: .*D[0-9]+' "$f"
  refute "${f#"$ROOT"/} is no longer 'to be decided'" grep -qF '(to be decided)' "$f"
done
# A project's AGENTS.md names its own copy of the trace check (finding 14).
# SC2016: the backticks are Markdown in the template, matched literally.
# shellcheck disable=SC2016
refute "the AGENTS template does not name the clone's check-trace-links.sh" \
  grep -qF '`scripts/check-trace-links.sh`' "$AGENTS_T"
check "the AGENTS template names .ai-workflow/check-trace-links.sh" \
  grep -qF '.ai-workflow/check-trace-links.sh' "$AGENTS_T"
# The script changes reach the docs: citations at a revision, the exact
# lock line, the test file first in the Test cell.
for f in "$VF" "$ROOT/templates/trace-brief.md"; do
  check "${f#"$ROOT"/} runs check-citations.sh --rev" grep -qF 'check-citations.sh --rev' "$f"
done
check "the test-writer brief writes the lock line at the start of a line" \
  grep -qF 'at the start of a line' "$ROOT/templates/test-writer-brief.md"
check "the test-writer brief puts the test file first in the Test cell" \
  grep -qF 'the file first' "$ROOT/templates/test-writer-brief.md"
# Ideas left for later have a file, and it is named where an agent parks
# one and in the layout.
IDEAS="$ROOT/docs/ideas.md"
check "docs/ideas.md exists" test -f "$IDEAS"
for f in "$COORD" "$ROOT/README.md"; do
  check "${f#"$ROOT"/} names docs/ideas.md" grep -qF 'docs/ideas.md' "$f"
done
# every_idea_complete <file>: each "## " entry has the five fields
every_idea_complete() {
  awk '
    /^## / { if (n) check(); n++; seen = "" ; next }
    /^- (Date|Source|What|Why not now|Revisit when): / { f = $0; sub(/^- /, "", f); sub(/: .*/, "", f); seen = seen "|" f }
    function check() { if (seen !~ /Date/ || seen !~ /Source/ || seen !~ /What/ || seen !~ /Why not now/ || seen !~ /Revisit when/) bad = 1 }
    END { if (n) check(); exit (bad || n < 8) }
  ' "$1"
}
check "every idea has a date, a source, what, why not now and when to revisit" every_idea_complete "$IDEAS"
printf '## One\n- Date: 2026-11-17\n- Source: x\n- What: y\n' > "$TMP/idea.md"
refute "an idea without why not now is noticed" every_idea_complete "$TMP/idea.md"

# --- the agent brief keeps parallel agents' scratch files apart
check "the agent brief names scratch files by project" grep -qF '`<project>-<task>-' "$ROOT/templates/agent-brief.md"

# --- the local gate guards main, not every push (D128): it runs before a
# push to main or the merge of a pull request; a push to another branch
# needs only the hook's commit check, so a feature branch may be pushed
# while the test writer's locked tests are still red.
BRIEF="$ROOT/templates/agent-brief.md"
WRITER="$ROOT/templates/test-writer-brief.md"
# gate_before_every_push <file...>: a line runs the gate or the tests
# before every push, other than before every push to main
gate_before_every_push() {
  grep -hiE 'before every push($|[^ ]| [^t]| t[^o])' "$@" | grep -qiE 'gate|tests'
}
refute "no doc runs the gate or the tests before every push" gate_before_every_push "${DOCS[@]}"
printf 'Run them, with the tests, lint, types and build, before every push.\n' > "$TMP/every-push.md"
check "a doc that runs the tests before every push is noticed" gate_before_every_push "$TMP/every-push.md"
# shellcheck disable=SC2016
printf 'Put it in the gate before every push to `main`.\n' > "$TMP/push-to-main.md"
refute "a gate before every push to main is not" gate_before_every_push "$TMP/push-to-main.md"
refute "the rules no longer run the local gate before every push" grep -qF 'Before every push, run the local gate' "$RULES"
refute "the AGENTS template no longer has the gate before every push" grep -qF 'The local gate before every push' "$AGENTS_T"
refute "the skill no longer has a branch push run the rest of the gate" grep -qF 'it runs the rest of the gate' "$VF"
refute "the agent brief no longer holds a branch push until its gate is green" \
  grep -qF 'once its gate (tests, lint, types, build) is green' "$BRIEF"
refute "the test-writer brief no longer forbids a push because its tests are red" \
  grep -qF 'Do not push: the locked tests' "$WRITER"
# shellcheck disable=SC2016
for f in "$RULES" "$SETUP" "$AGENTS_T" "$VF" "$ROOT/README.md"; do
  check "${f#"$ROOT"/} runs the gate before a push to main or the merge of a pull request" \
    grep -qF 'before a push to `main` or the merge of a pull request' "$f"
done
for f in "$RULES" "$AGENTS_T" "$VF" "$BRIEF" "$WRITER"; do
  check "${f#"$ROOT"/} lets a feature branch be pushed while its locked tests are red" \
    grep -qF 'locked tests are red' "$f"
done
# A branch push needing no gate never lets an implementer report red work
# as done.
check "the agent brief still runs Verify before work is reported done" grep -qF 'before you report it done' "$BRIEF"
for f in "$SETUP" "$VF"; do
  check "${f#"$ROOT"/} names D128" grep -qF 'D128' "$f"
done
check "docs/decisions.md records D128, amending D39 and D114" \
  grep -qE '^\| D128 \|.*D39.*D114' "$ROOT/docs/decisions.md"

# --- a showcase project merges on GitHub, where no local hook runs: a
# required CI check runs the feature checks and the walkthrough check on
# its pull requests, set up before its first feature pull request merges;
# until then the coordinator runs both by hand before the merge (D129).
check "the setup file has a showcase project with feature files add the CI job" \
  grep -qF 'A showcase project with feature files adds a CI job' "$SETUP"
# shellcheck disable=SC2016
check "the setup file makes that job a required check" grep -qF 'a required check in the ruleset on `main`' "$SETUP"
for f in "$SETUP" "$VF" "$AGENTS_T" "$ROOT/README.md"; do
  check "${f#"$ROOT"/} names D129" grep -qF 'D129' "$f"
done
# The by-hand run uses the hook's real interface: check-walkthrough
# [<commit>], installed next to pre-push.
check "the walkthrough hook takes a commit" grep -qxF '# Usage: check-walkthrough [<commit>]' "$ROOT/hooks/check-walkthrough"
check "the skill runs the walkthrough check by hand before a showcase merge" \
  grep -qF 'bash .githooks/check-walkthrough HEAD' "$VF"
# shellcheck disable=SC2016
check "the skill merges only the commit it checked" grep -qF -- '--match-head-commit "$(git rev-parse HEAD)"' "$VF"
check "the skill says a merge on GitHub runs no local hook" grep -qF 'runs no local hook' "$VF"
check "docs/decisions.md records D129, after D128" \
  grep -qE '^\| D129 \|.*required check' "$ROOT/docs/decisions.md"

# --- fixes from the final docs review of 2026-11-17
# Three fixes of the second docs review had no pin (finding 6): a solo
# feature waits for the hardening, the agent brief's lock comment no
# longer runs the checks on every push, and the skill runs the walkthrough
# check by hand until the showcase CI job exists.
check "the rules hold a feature until the hardening and the owner's walkthrough" \
  grep -qF "the hardening and the owner's walkthrough" "$RULES"
refute "the agent brief no longer checks the locked tests on every push" grep -qF 'on every push' "$BRIEF"
check "the skill runs the walkthrough check by hand until the CI job exists" grep -qF 'Until that job exists' "$VF"
# Plain short sentences (finding 11): the merge step splits the solo merge
# from the showcase merge, and the brief's push options and the setup
# file's showcase CI item are broken up.
# block <file> <text>: the list item holding the text, with its indented
# sub-items
block() { awk -v t="$2" 'index($0, t) { on = 1; print; next } on && /^ +[^ ]/ { print; next } on { exit }' "$1"; }
# longest_sentence: the most words in one sentence of the input; a
# sentence ends at ". " or at a template's " | "
longest_sentence() {
  awk '{ gsub(/\. | \| /, "\n"); n = split($0, s, "\n"); for (i = 1; i <= n; i++) { w = split(s[i], x, " "); if (w > m) m = w } } END { print m + 0 }'
}
short_sentences() { [ "$(block "$1" "$2" | longest_sentence)" -le 30 ]; }
merge_step_has() { block "$VF" '12. Merge' | grep -qE "^ +- $1: "; }
check "the skill's merge step has a solo item" merge_step_has Solo
check "the skill's merge step has a showcase item" merge_step_has Showcase
check "the skill's merge step keeps to short sentences" short_sentences "$VF" '12. Merge'
check "the agent brief's push options keep to short sentences" short_sentences "$BRIEF" '- Push / PR:'
SHOWCASE_CI='A showcase project with feature files adds a CI job'
check "the setup file's showcase CI item keeps to short sentences" short_sentences "$SETUP" "$SHOWCASE_CI"
check "the setup file's showcase CI item is a list" test "$(block "$SETUP" "$SHOWCASE_CI" | wc -l)" -ge 4
printf -- '- A sentence that goes on%s.\n  - A short one.\n' "$(printf ' and on%.0s' $(seq 1 15))" > "$TMP/long-sentence.md"
refute "a long sentence is noticed" short_sentences "$TMP/long-sentence.md" 'A sentence'
printf -- '- A short one.\n  - A sentence that goes on%s.\n- Another item.\n' "$(printf ' and on%.0s' $(seq 1 15))" > "$TMP/long-sub-item.md"
refute "a long sentence in a sub-item is noticed" short_sentences "$TMP/long-sub-item.md" 'A short one'
# The by-hand walkthrough command works in every install mode (finding
# 2): .git/hooks/ is not a folder in a linked worktree, where .git is a
# file, and a CI job runs the committed .githooks/ copy. install.test.sh
# runs the skill's commands.
# shellcheck disable=SC2016
check "the skill gives the --git-hooks walkthrough command that works in a worktree" \
  grep -qF 'bash "$(git rev-parse --git-path hooks)/check-walkthrough" HEAD' "$VF"
for f in "$VF" "$SETUP"; do
  refute "${f#"$ROOT"/} no longer runs .git/hooks/check-walkthrough" grep -qF '.git/hooks/check-walkthrough' "$f"
done
check "the setup file says the CI job needs the hooks committed" grep -qF 'needs the hooks committed' "$SETUP"
# A decision row names the rows it changes and the question its owner's
# words answered (findings 1 and 5).
# in_row <ID> <text>: that row of docs/decisions.md holds the text
in_row() { grep -E "^\| $1 \|" "$ROOT/docs/decisions.md" | grep -qF -- "$2"; }
check "D129 names the rows it refines, D77 and D114" \
  in_row D129 'Refines D77 (the walkthrough enforced by the pre-push hook) and D114'
check "D114 quotes the question its owner's answer settled" \
  in_row D114 'answering "Apply the feature checks and the walkthrough check only to pushes to main?"'
refute "in_row reads only the row named" in_row D128 'Refines D77'
# A private showcase repository writes no CI job: its Actions minutes are
# scarce (D39), so it runs both checks by hand before each merge (finding
# 4). The owner settled only the public case, so D129 leaves this out.
for f in "$SETUP" "$VF" "$AGENTS_T" "$ROOT/README.md"; do
  check "${f#"$ROOT"/} has a private showcase repository write no job" grep -qF 'writes no job' "$f"
done
refute "the setup file no longer leaves a private repository's job unclear" grep -qF 'keeps the by-hand run' "$SETUP"
refute "D129 no longer settles the private case" in_row D129 'private showcase repository'
# A solo change is reviewed before its push to main, not before each
# backup push of a feature branch (finding 7).
# shellcheck disable=SC2016
for f in "$RULES" "$AGENTS_T" "$COORD"; do
  check "${f#"$ROOT"/} reviews a solo change before the push to main" \
    grep -qF 'non-trivial change before the push to `main`' "$f"
done
refute "the AGENTS template no longer reviews before pushing" grep -qF 'before pushing any non-trivial change' "$AGENTS_T"
# Before the implementation a feature branch's gate is red by design, so
# the coordinator re-runs the brief's Verify there, not the gate (finding
# 8, D128).
check "coordinating re-runs the brief's Verify while the locked tests are red" \
  grep -qF "re-run the brief's Verify instead of the gate" "$COORD"
# The CI-template idea names D129, whose showcase job is its first
# candidate (finding 9).
idea_8_says() { awk '/^## 8\. / { on = 1; next } on && /^## / { exit } on' "$IDEAS" | grep -qF -- "$1"; }
check "idea 8 names D129" idea_8_says 'D129'
check "idea 8 names the showcase CI job as its first candidate" idea_8_says 'first candidate'
refute "idea_8_says reads only idea 8" idea_8_says 'Formal verification'

# --- the gate half of the CI-template idea is built (D137): a public
# showcase project with feature files copies templates/feature-check.yml
# and fills in its toolchain step instead of writing the job; the
# scheduled mutation run stays deferred.
for f in "$SETUP" "$VF" "$AGENTS_T" "$ROOT/README.md"; do
  check "${f#"$ROOT"/} names templates/feature-check.yml" grep -qF 'templates/feature-check.yml' "$f"
done
for f in "$SETUP" "$ROOT/README.md"; do
  check "${f#"$ROOT"/} names D137" grep -qF 'D137' "$f"
done
refute "the setup file no longer has the project write the job for its stack" \
  grep -qF 'writes the job for its own stack' "$SETUP"
refute "the readme no longer says no template runs the gate" grep -qF 'no template does yet' "$ROOT/README.md"
refute "the AGENTS template no longer leaves the workflow file a placeholder" \
  grep -qF '<workflow file>' "$AGENTS_T"
check "the readme lists the template" grep -qE '^  feature-check\.yml +CI job' "$ROOT/README.md"
# shellcheck disable=SC2016
check "the readme has the ruleset require feature-check" grep -qF 'also requires `feature-check`' "$ROOT/README.md"
# in_ci_item <text>: the setup file's showcase CI item holds the text
in_ci_item() { block "$SETUP" "$SHOWCASE_CI" | grep -qF -- "$1"; }
# shellcheck disable=SC2016
for text in 'fills in its toolchain step' 'installs the toolchain and the dependencies' \
  'Until then that step fails the job' 'The check to require is `feature-check`' \
  "The check scripts come from the pull request's base, so editing them in the pull request does not switch them off" \
  'come from the pull request; D59 accepts that, since tier 1 does not guard against tampering'; do
  check "the setup file's showcase CI item says: $text" in_ci_item "$text"
done
# A pull request can still delete the step from the workflow file, so no
# doc says it "cannot switch them off" (re-review nit 1).
refute "the setup file's showcase CI item does not say a pull request cannot switch the checks off" \
  in_ci_item 'cannot switch them off'
# Only the check scripts come from the base: the workflow, the config,
# the tests and the feature files come from the pull request (D59), so
# neither the setup file nor the readme claims a change cannot weaken
# its own check (review finding B).
refute "the setup file's showcase CI item does not claim a change cannot weaken its check" \
  in_ci_item 'cannot weaken its own check'
# readme_ci <text>: the readme's paragraph on the feature-check job holds the text
# SC2016: the backticks are Markdown in the readme, matched literally.
# shellcheck disable=SC2016
readme_ci() { grep -F '[`templates/feature-check.yml`]' "$ROOT/README.md" | grep -qF -- "$1"; }
refute "the readme's feature-check paragraph does not claim it either" readme_ci 'cannot weaken its own check'
# (Without "tier 1": the tier 2 check reads that line's "runs both".)
for text in 'editing them in the pull request does not switch them off' \
  'come from the pull request; D59 accepts that'; do
  check "the readme's feature-check paragraph says: $text" readme_ci "$text"
done
refute "the readme's feature-check paragraph does not say a pull request cannot switch the checks off" \
  readme_ci 'cannot switch them off'
check "the setup file keeps the mutation run deferred after D137" grep -qF 'again in D137' "$SETUP"
check "idea 8 marks its gate half taken up by D137" idea_8_says 'Taken up, the gate half: D137'
check "idea 8 says its mutation half still waits" idea_8_says 'The mutation half still waits'
check "docs/decisions.md records D137, amending D116" \
  grep -qE '^\| D137 \|.*templates/feature-check\.yml.*Amends D116' "$ROOT/docs/decisions.md"
# D129 had each project write its own job and chose against a ready
# template, so D137 names it as well (review finding F).
check "D137 says it also amends D129" \
  in_row D137 'Amends D116, and D129, under which each project wrote its own job. |'
# install.sh's help names the template instead of a job a project writes
# (review finding G).
refute "install.sh no longer waits for a project to write a CI job" \
  grep -qF 'once a project' "$ROOT/hooks/install.sh"
check "install.sh names templates/feature-check.yml" grep -qF 'templates/feature-check.yml' "$ROOT/hooks/install.sh"

# --- a pull request behind main is checked again before it merges
# (D141, review finding C): two pull requests that each pass can break
# main together, so the required check is strict, and the by-hand run
# merges only a head that contains the current main.
for text in '"Require branches to be up to date before merging"' 'D141'; do
  check "the setup file's showcase CI item says: $text" in_ci_item "$text"
done
# shellcheck disable=SC2016
readme_ruleset() { grep -F 'also requires `feature-check`' "$ROOT/README.md" | grep -qF -- "$1"; }
for text in 'up to date before merging' 'D141'; do
  check "the readme's ruleset item says: $text" readme_ruleset "$text"
done
merge_step_says() { block "$VF" '12. Merge' | grep -qF -- "$1"; }
check "the by-hand merge checks that the head contains main" \
  merge_step_says 'git merge-base --is-ancestor origin/main HEAD'
check "and otherwise updates the branch and checks again" \
  merge_step_says 'otherwise update the branch and run the checks again'
check "docs/decisions.md records D141 under D60" \
  grep -qE '^\| D141 \|.*up to date before merging.*agent under D60 · checked \(https://docs\.github\.com/' "$ROOT/docs/decisions.md"
# D141 adds to D129's ruleset, so its Decision cell names it (re-review nit 2).
check "D141's decision ends by refining D129" in_row D141 'feature-check template. Refines D129. |'

# --- a migrated project's drift (D153): no install records the upgrade
# notes as followed, so a new or migrated project's setup ends by doing
# it (D156), and the templates a project keeps in step, commitlint's
# config included, are copied with the template helper.
in_kickoff() { section "$SETUP" 'Kickoff (new project)' | grep -qF -- "$1"; }
check "the kickoff ends by recording the upgrade notes as followed" in_kickoff 'copy-template.sh --notes-followed'
check "so does the migration" in_migration_steps 'copy-template.sh --notes-followed'
in_copies() { section "$SETUP" 'Copies of ai-workflow files' | grep -qF -- "$1"; }
for name in commit-check.yml feature-check.yml dependabot.yml gate.conf commitlint.config.mjs; do
  check "the setup file copies $name with the template helper" in_copies "$name"
done

# --- rules taken from a hackathon organiser's engineering rules, on the
# owner's instruction (D176). Money, error detail and the clock are in
# the always-loaded rules, since they bind whoever writes the code (D177
# to D179); each check pins the part of the sentence that carries the
# rule.
for text in 'whole number of minor units' 'never floating point' 'rounded once' \
  'never a raw error message or a stack trace' 'the clock and randomness are IO' \
  'takes the time and the seed as arguments'; do
  check "the rules keep: $text" grep -qF -- "$text" "$RULES"
done
check "the review brief looks for error detail sent to a caller" \
  grep -qF 'error detail sent to a caller' "$ROOT/templates/review-brief.md"
check "D176 is the owner's instruction, in the owner's words" in_row D176 'Owner (2026-11-23): "'
check "D176 has the organiser's rules as its evidence" \
  in_row D176 '· instruction · checked (https://github.com/Tonttu84/northfina-lease-loop/blob/'
# under_d176 <ID>: that row is the agent's choice within D176, with the
# organiser's rules file as its evidence
under_d176() { in_row "$1" '· agent under D176 · checked (https://github.com/Tonttu84/northfina-lease-loop/blob/'; }
for id in D177 D178 D179; do
  check "docs/decisions.md records $id under D176" under_d176 "$id"
done

# --- every project scans for secrets (D180): the rule is always loaded
# and the scan is part of the gate; the steps are a section of the setup
# file that the kickoff and the migration point to. The cold review
# changed four lines of the first draft without failing a check, so
# these pin what each step must say. SC2016: the backticks are Markdown.
# shellcheck disable=SC2016
for text in 'No secret is committed' 'a secret scan checks the staged files before every commit' \
  'build, the secret scan, the `pre-push` commit check'; do
  check "the rules keep: $text" grep -qF -- "$text" "$RULES"
done
in_scan() { section "$SETUP" 'The secret scan' | grep -qF -- "$1"; }
# shellcheck disable=SC2016
for text in 'scans every staged file, ignored or not' 'refuses the commit on a finding, and when the scanner is missing' \
  'scans the files git tracks (`git ls-files`), not the untracked files that `.gitignore` hides' \
  'is in a file the committed `.gitignore` ignores' 'is found the next time the gate runs' 'agent'"'"'s choice' \
  'git update-index --add --chmod=+x .githooks/pre-commit' '--git-hooks' \
  'git diff --cached --name-only -z --diff-filter=d | xargs -0 -r npx --no -- secretlint --no-gitignore --no-glob' \
  'git ls-files -z | xargs -0 -r npx --no -- secretlint --no-gitignore --no-glob' 'rotated at its provider' \
  'the commit must be refused' 'run the gate'"'"'s `command` by hand' 'its secret scan must be the step that fails'; do
  check "the secret scan section says: $text" in_scan "$text"
done
check "the kickoff adds the secret scan" in_kickoff 'secret scan'
check "so does the migration" in_migration_steps 'secret scan'
check "the migration untracks a file it starts to ignore" in_migration_steps 'git rm --cached'
check "and rotates its values, which the scan can no longer see" \
  in_migration_steps 'rotate its values, since the history keeps them'
# in_scan_note <text>: the upgrade note for the secret scan holds the text
in_scan_note() {
  awk '/^## .*secret scan/ { on = 1; next } on && /^## / { exit } on' "$ROOT/docs/upgrading.md" | grep -qF -- "$1"
}
for text in 'rotate their values, since the history keeps them' 'run by hand while that file is staged'; do
  check "the upgrade note for the secret scan says: $text" in_scan_note "$text"
done
check "the setup file's gate holds the secret scan" grep -qF '(tests, lint, types, build, the secret scan)' "$SETUP"
check "the AGENTS template has a command for the scan of the tracked files" \
  grep -qF '| Secret scan of the tracked files' "$ROOT/templates/AGENTS.md"
check "the AGENTS template's gate holds the secret scan" \
  grep -qF '(tests, lint, types, build, the secret scan;' "$ROOT/templates/AGENTS.md"
check "the gate.conf template's gate holds the secret scan" grep -qF 'build and the secret' "$ROOT/templates/gate.conf"
check "the readme's setup summary names the secret scan" grep -qF 'the hooks, the secret scan, CI' "$ROOT/README.md"
check "docs/decisions.md records D180 under D176" under_d176 D180
check "D180 is rechecked, since scanners change" in_row D180 '· recheck 2027-05-23 |'
# A scanner reads the working-tree copy, so the hook first refuses a
# staged file with unstaged changes: the copy scanned is the copy
# committed (D185).
# shellcheck disable=SC2016
for text in 'refuses the commit while a staged file has changes that are not staged' \
  'stage the whole file' 'the copy scanned is the copy committed' \
  'git diff --cached --name-only -z --diff-filter=d | xargs -0 -r git --literal-pathspecs -c core.quotePath=false diff --name-only --exit-code --ignore-submodules=dirty -- ||' \
  'change it again without staging the change: the commit must be refused as well'; do
  check "the secret scan section says: $text" in_scan "$text"
done
check "the upgrade note for the secret scan has the hook refuse unstaged changes" \
  in_scan_note 'refuse a staged file with unstaged changes'
# Not every scanner reads the working tree (gitleaks' staged mode reads
# the index): the claim is about one given the staged paths.
check "the secret scan section says which scanners read the working tree" \
  in_scan 'A scanner given the staged paths reads their copies in the working tree'
refute "it does not say every scanner reads the working tree" \
  in_scan 'A scanner reads the copy in the working tree'
# A staged gitlink is what is committed, so changed files inside the
# submodule, which `git add` cannot stage, do not stop the commit.
# shellcheck disable=SC2016
check "the secret scan section says why the diff skips dirty submodules" \
  in_scan '`--ignore-submodules=dirty` leaves out changed files inside a submodule'
check "D185 names the dirty submodules it skips" in_row D185 '--ignore-submodules=dirty'
# shellcheck disable=SC2016
check "D185's refusal names the files" in_row D185 '`git diff --name-only --exit-code` over the staged files'
check "D185 prints a non-ASCII name as typed" in_row D185 '-c core.quotePath=false'
check "D185 is the agent's choice under D180" in_row D185 '· agent under D180 ·'
# shellcheck disable=SC2016
check "D185 names its cost: no commit of part of a file" \
  in_row D185 'a commit of part of a file (`git add -p`, `git commit -p`) is always refused, even when the part held back is harmless'
# shellcheck disable=SC2016
for text in 'git show :<path>' 'reads stdin' 'documenting the gap'; do
  check "D185 was chosen against: $text" in_row D185 "$text"
done

# --- a project's domain rule names its check where one is possible (D181)
check "the AGENTS template names the check beside a domain rule" \
  grep -qF 'with the test or script that checks it where a check is possible' "$ROOT/templates/AGENTS.md"
check "docs/decisions.md records D181 under D176" under_d176 D181

# --- what was not taken (D182): two limits wait as ideas 9 and 10, and
# the owner's earlier decisions on CI and the gate stand
# idea_says <n> <text>: entry n of docs/ideas.md holds the text
idea_says() {
  awk -v h="## $1. " 'index($0, h) == 1 { on = 1; next } on && /^## / { exit } on' "$IDEAS" | grep -qF -- "$2"
}
check "idea 9 is the file-length limit left out by D182" idea_says 9 'D182'
check "idea 9 names the function limits it would sit beside" idea_says 9 'templates/function-limits.md'
check "idea 10 is the coverage floor left out by D182" idea_says 10 'D182'
refute "an idea's check reads only that entry" idea_says 9 'D75'
check "docs/decisions.md records D182 under D176" under_d176 D182
check "D182 names both ideas" in_row D182 'entries 9 and 10'
# This repository has no scanner yet (D180); idea 11 says when it would.
check "D180 points to the idea of a scan in this repository" in_row D180 'entry 11'
check "idea 11 is the secret scan in this repository, from D180" idea_says 11 'D180'
check "D182 leaves CI and the gate as D39 and D128 decided" in_row D182 'stay as D39 and D128 decided'

# --- no squash merges in the owner's repositories (D183): a pull
# request merges with a merge commit, the other methods are turned off
# (D184), and no doc squash-merges on the owner's word any more.
# shellcheck disable=SC2016
for text in 'with a merge commit' 'Never squash or rebase a pull request into `main`' \
  'a repository the owner does not own whose rules require a squash'; do
  check "the rules keep: $text" grep -qF -- "$text" "$RULES"
done
# refute_grep <text> <file>: the file does not hold the text
refute_grep() { ! grep -qF -- "$1" "$2"; }
# squash_merges <file...>: a doc that still squash-merges a pull request
squash_merges() { grep -nE 'gh pr merge[^`]*--squash|squash-merge on the owner|review and a squash-merge' "$@"; }
refute "no doc squash-merges a pull request" squash_merges "${DOCS[@]}" "$ROOT"/templates/*.yml
# shellcheck disable=SC2016
printf 'Merge it: `gh pr merge 7 --squash --match-head-commit abc`.\n' > "$TMP/squash.md"
check "a doc that squash-merges is noticed" squash_merges "$TMP/squash.md" > /dev/null
check "the skill merges the commit it checked with a merge commit" \
  merge_step_says 'gh pr merge <number> --merge --match-head-commit'
check "the AGENTS template's showcase kind merges with a merge commit" \
  grep -qF 'merge commit on the owner'"'"'s word (never a squash' "$AGENTS_T"
check "the readme turns the other merge methods off" \
  grep -qF -- '-F allow_merge_commit=true -F allow_squash_merge=false -F allow_rebase_merge=false' "$ROOT/README.md"
check "the commit-check template no longer sets the squash title" \
  refute_grep 'squash_merge_commit_title' "$ROOT/templates/commit-check.yml"
check "D183 is the owner's instruction, in the owner's words" \
  in_row D183 'Owner (2026-11-24): "No squash merging unless the Repo is not my own and rules require it"'
check "D183 holds the owner's reason of 2026-11-28" \
  in_row D183 'Owner (2026-11-28): "I think squash merging is out in the general AI workflow rules, it is only AI reading them and we lose some things when we squash so there is little sense in compacting"'
check "D183 is an instruction that replaces D17's squash-merge" in_row D183 'Replaces the squash-merge of D17'
check "D183's Meta says instruction" in_row D183 '2026-11-24 · instruction · '
check "D184 picks the merge commit under D183" in_row D184 '2026-11-24 · agent under D183 · '
check "D184 says why not a rebase merge" in_row D184 'rewrites the commits'
check "D184's setting names were checked against the repository" \
  in_row D184 '· checked (gh api repos/Tonttu84/ai-workflow, 2026-11-28) ·'
refute "D184 no longer takes the setting names from memory" in_row D184 'from memory'
# D95 and D108 never ask for an ancestor of main; what a rewrite breaks
# is finding the commit once the pull request's branch is gone.
# shellcheck disable=SC2016
refute "D184 does not claim a named commit must be an ancestor of main" in_row D184 'ancestor of `main`'
check "D184 says the rewritten commit is lost with the branch (D78)" \
  in_row D184 'once the pull request'"'"'s branch is gone, only the pull request'"'"'s ref holds it (D78)'
check "D184 says a commit a project's record names would be on no branch (D168)" \
  in_row D184 'would be on no branch (D168)'
# Folding a fixup! commit rewrites every commit from its target on, and
# rewording it every commit from the fixup itself on, so the setup file
# says when either is allowed and what a rewrite needs after that.
in_ci_settings() { section "$SETUP" 'CI and repository settings' | grep -qF -- "$1"; }
# shellcheck disable=SC2016
for text in 'make review fixes as commits with subjects of their own from the start' \
  'fold or reword a `fixup!` commit only while no `Walkthrough:` or `Locked tests:` line names the commit you rewrite or any commit after it' \
  'folding rewrites from the target on, rewording from the fixup itself on' 'a commit on no branch' \
  'fold fixups before the walkthrough' 'needs the line recorded again at the new SHA' \
  'a new walkthrough, which waits for the owner'"'"'s word, or a new `Locked tests:` line' \
  'the commit check fails on `fixup!` subjects'; do
  check "the setup file's merge settings say: $text" in_ci_settings "$text"
done
# The commit-check template's comment gives the same condition, briefly:
# a line that names the target itself counts, and so do Locked tests:.
check "the commit-check template folds fixups only while no line names the target or a later commit" \
  grep -qF '#     the target or a later commit (ai-workflow rules/setup.md).' "$ROOT/templates/commit-check.yml"
check "the commit-check template names both kinds of line" \
  grep -qF '#     on the branch while no Walkthrough: or Locked tests: line names' "$ROOT/templates/commit-check.yml"
refute "the commit-check template does not leave out the target itself" \
  grep -qF 'before a walkthrough names a later commit' "$ROOT/templates/commit-check.yml"
check "the check-commits hook's comment folds fixups into their targets" \
  grep -qF 'fold them into their' "$ROOT/hooks/check-commits"
refute "the check-commits hook's comment no longer squashes them" \
  grep -qF 'squash them first' "$ROOT/hooks/check-commits"
# Rewording a fixup that is not HEAD moves every commit after it, the
# walkthrough's commit among them (the second review, finding 1).
# shellcheck disable=SC2016
refute "the setup file does not say a reword leaves the commits alone" \
  in_ci_settings 'reword the `fixup!` commit into a commit of its own instead'
# Rebasing a branch onto main gives every one of its commits a new SHA,
# as folding a fixup does, so a branch is brought up to date by a rebase
# only while no line names one of its commits, and by a merge of main
# after that (D186). The setup file says so. The merge step comes after
# the walkthrough, when both lines name the branch's commits, so it only
# merges (the cold review, finding 2).
# shellcheck disable=SC2016
UPDATE_REBASE='rebase it onto `main` (`git rebase origin/main`) only while no `Walkthrough:` or `Locked tests:` line names one of its commits'
# shellcheck disable=SC2016
for text in 'merging `main` into it (`git merge origin/main`), which keeps the SHAs of its commits' \
  'Never rebase it here: its `Walkthrough:` and `Locked tests:` lines name its commits by now' \
  'so such a line would then point at a commit on no branch' '(D186, `rules/setup.md`)'; do
  check "the merge step updates a branch so: $text" merge_step_says "$text"
done
refute "the merge step offers no rebase it cannot take" merge_step_says 'Or rebase it onto'
# shellcheck disable=SC2016
for text in 'Bring a branch up to date with `main` under the same condition' "$UPDATE_REBASE" \
  'From then on, merge `main` into it (`git merge origin/main`), which keeps the SHAs' \
  'A rebase gives every commit of the branch a new SHA' \
  'the commit check passes the merge commit git writes' \
  'its "Update branch" button merges; never "Update with rebase" once a `Walkthrough:` or `Locked tests:` line names one of its commits'; do
  check "the setup file's merge settings say: $text" in_ci_settings "$text"
done
check "D186 is an agent's choice under D183, checked" in_row D186 '2026-11-28 · agent under D183 · checked ('
check "D186 says a rebase gives the branch's commits new SHAs" in_row D186 'new SHA'
# shellcheck disable=SC2016
check "D186 updates the branch by a true merge of main" in_row D186 'by merging `main` into it (`git merge origin/main`)'
refute "D186 never squashes main into the branch" in_row D186 '--squash'
check "D186 says the walkthrough check accepts a commit the merge of main keeps" \
  in_row D186 'tests/feature-check.test.sh'
# in_note <file> <date> <id> <text>: the upgrade entry dated <date> whose
# heading ends in "(<id>)" holds the text; no other entry is read
in_note() {
  awk -v d="## $2: " -v id="($3)" '
    /^## / { on = index($0, d) == 1 && substr($0, length($0) - length(id) + 1) == id; next }
    on' "$1" | grep -qF -- "$4"
}
MERGE_METHODS='-F allow_merge_commit=true -F allow_squash_merge=false -F allow_rebase_merge=false'
check "the D183 upgrade note turns squash and rebase merging off" \
  in_note "$ROOT/docs/upgrading.md" 2026-11-24 D183 "$MERGE_METHODS"
printf '## 2026-11-24: No squash merges (D183)\n\n- Do: %s.\n' \
  '-F allow_merge_commit=true -F allow_squash_merge=false -F allow_rebase_merge=true' > "$TMP/rebase-on.md"
refute "a D183 note that leaves rebase merging on is noticed" \
  in_note "$TMP/rebase-on.md" 2026-11-24 D183 "$MERGE_METHODS"
printf '## 2026-11-24: No squash merges (D183)\n\n- Do: x.\n\n## 2026-11-25: Other (D1)\n\n- Do: %s.\n' \
  "$MERGE_METHODS" > "$TMP/other-entry.md"
refute "the D183 note's check reads only that entry" \
  in_note "$TMP/other-entry.md" 2026-11-24 D183 "$MERGE_METHODS"

# --- heavy local work leaves the owner's machine usable (D187). The rule
# binds every agent, so it stays in the always-loaded rules; the setup
# file, the gate template, the briefs that run heavy work and the
# coordinator's parallel agents carry it, and migrated projects get a note.
check "the rules keep heavy local work to half the cores" grep -qF 'at most half the cores in all' "$RULES"
check "the rules lower its priority" grep -qF 'at a lowered priority where the platform allows' "$RULES"
check "the setup file sets the tools' worker counts" grep -qF "Vitest's \`maxWorkers\`" "$SETUP"
# SC2016: the backticks are Markdown in the setup file, matched literally.
# shellcheck disable=SC2016
check "the setup file starts the gate niced" grep -qF 'start the gate'"'"'s `command` with `nice -n 10`' "$SETUP"
check "the gate.conf template's example gate runs niced" \
  grep -qxF 'command = nice -n 10 make test lint' "$ROOT/templates/gate.conf"
check "this repository's gate runs niced" grep -qxF 'command = nice -n 10 make test lint' "$ROOT/gate.conf"
check "the agent brief keeps heavy runs to half the cores" grep -qF 'half the cores' "$ROOT/templates/agent-brief.md"
check "the hardening brief caps the mutation run" grep -qF 'half the cores' "$HARDEN"
check "coordinating shares the half among parallel agents" grep -qF 'half the cores' "$COORD"
check "the D187 upgrade note asks for the worker counts" \
  in_note "$ROOT/docs/upgrading.md" 2026-11-29 D187 'half the cores'

finish
