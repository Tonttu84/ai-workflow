#!/usr/bin/env bash
# Tests for tests/run.sh, the runner itself: a copy of it runs fixture
# test files in a throwaway folder. A failing, killed, lost or missing
# file fails the run, the output keeps the files' order, TEST_JOBS=1 runs
# one file at a time, more jobs run files at the same time, and
# TEST_TIMES=1 adds the job count and each file's time. By default the
# runner runs half as many files at once as there are cores, each at
# niceness 10 (or at its own when that is higher), so a run leaves the
# owner's machine responsive: the owner's own programs come first.
set -u
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"
make_tmp

# fixtures: a fresh folder with a copy of the runner and no test files
fixtures() {
  rm -rf "$TMP/fx"
  mkdir -p "$TMP/fx/tests"
  cp "$ROOT/tests/run.sh" "$TMP/fx/tests/run.sh"
}
# fixture <name> <body>: a test file in the fixture folder
fixture() { printf '%s\n' "$2" > "$TMP/fx/tests/$1.test.sh"; }
# launch [variable=value...]: starts the copy in the background with
# those variables set and without the TEST_JOBS and TEST_TIMES of the run
# that runs this file; stdout in $TMP/out, stderr in $TMP/err, its PID in
# $TMP/runner.pid, and its exit status in $TMP/status once it ends.
# The copy starts with SIGINT at its default, as under a terminal: where
# this file was started with SIGINT ignored (the Linux CI job failed as
# if it was), a shell cannot trap it, and the INT checks below fail
# though the runner is right.
# GNU env 8.31 and later can reset it; elsewhere SIGINT stays as it is.
default_int=()
env --default-signal=INT true 2> /dev/null && default_int=(--default-signal=INT)
launch() {
  rm -f "$TMP/status" "$TMP/runner.pid"
  (
    # SC2016: the inner shell expands $$, $0 and $@.
    # shellcheck disable=SC2016
    bash -c 'echo "$$" > "$0"; exec "$@"' "$TMP/runner.pid" \
      env ${default_int[@]+"${default_int[@]}"} -u TEST_JOBS -u TEST_TIMES "$@" \
      bash "$TMP/fx/tests/run.sh" > "$TMP/out" 2> "$TMP/err"
    echo "$?" > "$TMP/status"
  ) &
  launched=$!
}
# await: waits for the launched run, at most $RUN_LIMIT seconds. A run
# still going then is stopped (TERM, KILL 5 s later), and this file fails
# and ends there, so a hanging runner cannot hang it.
RUN_LIMIT=120
await() {
  local n=0
  while [ ! -e "$TMP/status" ] && [ "$n" -lt $((RUN_LIMIT * 10)) ]; do
    sleep 0.1
    n=$((n + 1))
  done
  if [ ! -e "$TMP/status" ]; then
    kill -TERM "$(cat "$TMP/runner.pid")" 2> /dev/null
    n=0
    while [ ! -e "$TMP/status" ] && [ "$n" -lt 50 ]; do sleep 0.1; n=$((n + 1)); done
    kill -KILL "$(cat "$TMP/runner.pid")" "$launched" 2> /dev/null
    fail "the runner finished within $RUN_LIMIT s"
    finish
    exit 1
  fi
  wait "$launched" # the status file is whole once the subshell has exited
}
# runs [variable=value...]: launches the copy and waits for it
runs() {
  launch "$@"
  await
}
status() { [ "$(cat "$TMP/status")" = "$1" ]; }
said() { grep -qF -- "$1" "$TMP/out" "$TMP/err"; }
all_passed() { grep -qx 'all tests passed' "$TMP/out"; }

# --- all pass
fixtures
fixture a 'echo a: 1 passed, 0 failed'
fixture b 'echo b: 1 passed, 0 failed'
runs
check "files that pass: the run passes" status 0
check "it says all tests passed" all_passed
check "it prints each file's output, in order" test "$(cat "$TMP/out")" = "$(printf '%s\n' \
  'a: 1 passed, 0 failed' 'b: 1 passed, 0 failed' 'all tests passed')"

# --- a failing file
fixtures
fixture a 'echo a ran'
fixture b 'echo "FAIL: b broke" >&2; exit 1'
fixture c 'echo c ran'
for jobs in 1 3; do
  runs TEST_JOBS=$jobs
  check "a failing file fails the run (jobs $jobs)" status 1
  refute "it does not say all tests passed (failing, jobs $jobs)" all_passed
  check "it says some tests failed (jobs $jobs)" said 'some tests failed'
  check "it names the failing file (jobs $jobs)" said 'b.test.sh'
  check "it shows the file's own failure (jobs $jobs)" said 'FAIL: b broke'
  check "the files after it still run (jobs $jobs)" said 'c ran'
done

# --- a file killed by a signal
fixtures
fixture a 'echo a ran'
fixture b "echo b starts; kill -KILL \$\$"
for jobs in 1 2; do
  runs TEST_JOBS=$jobs
  check "a file killed by a signal fails the run (jobs $jobs)" status 1
  refute "it does not say all tests passed (killed, jobs $jobs)" all_passed
  check "it names the killed file (jobs $jobs)" said 'b.test.sh'
done

# --- a file that never starts: it is gone by the time its turn comes
fixtures
fixture a "rm -f \"\$(dirname \"\$0\")/b.test.sh\"; echo a ran"
fixture b 'echo b ran'
runs TEST_JOBS=1
check "a file that never starts fails the run" status 1
refute "it does not say all tests passed (never started)" all_passed
refute "the missing file did not run" said 'b ran'
check "it names the file that never started" said 'b.test.sh'

# --- a file whose result is lost: what runs it is killed
fixtures
fixture a 'echo a ran'
fixture b "kill -KILL \$PPID; sleep 2"
fixture c 'echo c ran'
for jobs in 1 3; do
  runs TEST_JOBS=$jobs
  check "a file whose result is lost fails the run (jobs $jobs)" status 1
  refute "it does not say all tests passed (lost, jobs $jobs)" all_passed
  check "it names the file with no result (jobs $jobs)" said 'b.test.sh'
  check "the files after it still run (lost, jobs $jobs)" said 'c ran'
done

# --- the output order is the files' order, each file's output in one
# piece, stdout and stderr together, however long each file takes
fixtures
fixture a 'echo a out; sleep 3; echo a err >&2; echo a end'
fixture b 'echo b out; sleep 1; echo b err >&2; echo b end'
fixture c 'echo c out; echo c err >&2; echo c end'
for jobs in 1 3; do
  runs TEST_JOBS=$jobs
  check "the files pass (order, jobs $jobs)" status 0
  check "the output keeps the files' order (jobs $jobs)" \
    test "$(cat "$TMP/out")" = "$(printf '%s\n' 'a out' 'a err' 'a end' \
      'b out' 'b err' 'b end' 'c out' 'c err' 'c end' 'all tests passed')"
  cp "$TMP/out" "$TMP/out.$jobs"
done
check "the output is the same with one job and with three" cmp -s "$TMP/out.1" "$TMP/out.3"

# Without a FIFO to wait on (mkfifo fails), the runner polls instead:
# the same output, and a failing file still fails the run.
mkdir -p "$TMP/nofifo"
printf '#!/bin/sh\nexit 1\n' > "$TMP/nofifo/mkfifo"
chmod +x "$TMP/nofifo/mkfifo"
runs TEST_JOBS=3 PATH="$TMP/nofifo:$PATH"
check "without mkfifo the files pass" status 0
check "and the output is the same" cmp -s "$TMP/out.1" "$TMP/out"
fixture b 'echo b out; exit 1'
runs TEST_JOBS=3 PATH="$TMP/nofifo:$PATH"
check "without mkfifo a failing file fails the run" status 1
check "and is named" said 'failed: tests/b.test.sh'

# With the FIFO the runner waits with a builtin and starts no sleep;
# without it, it polls with sleep. A sleep on PATH that logs each call
# counts them. The files start none, and the first one counts for a
# while, so the runner always has to wait for it.
fixtures
# SC2016: the fixture's shell expands $i.
# shellcheck disable=SC2016
fixture a 'i=0; while [ "$i" -lt 50000 ]; do i=$((i + 1)); done; echo a'
fixture b 'echo b'
mkdir -p "$TMP/sleeps"
printf '#!/bin/sh\necho "$*" >> "%s"\nexec "%s" "$@"\n' "$TMP/sleeps.log" "$(command -v sleep)" \
  > "$TMP/sleeps/sleep"
chmod +x "$TMP/sleeps/sleep"
sleeps() { # the number of sleeps logged
  if [ -f "$TMP/sleeps.log" ]; then wc -l < "$TMP/sleeps.log" | tr -d ' '; else echo 0; fi
}
rm -f "$TMP/sleeps.log"
runs TEST_JOBS=1 PATH="$TMP/sleeps:$PATH"
check "the files pass (FIFO)" status 0
check "with a FIFO the runner starts no sleep ($(sleeps))" test "$(sleeps)" -eq 0
rm -f "$TMP/sleeps.log"
runs TEST_JOBS=1 PATH="$TMP/sleeps:$TMP/nofifo:$PATH"
check "the files pass (no FIFO)" status 0
check "without one it polls with sleep ($(sleeps))" test "$(sleeps)" -gt 0

# The test files do not get the runner's FIFO (fd 9).
fixtures
fixture a 'if (: >&9) 2> /dev/null; then echo "fd 9 is open"; exit 1; fi'
runs TEST_JOBS=1
check "a test file does not inherit the FIFO" status 0
refute "it says so" said 'fd 9 is open'

# --- stopping the runner (TERM or INT) stops its files, names the ones
# that did not finish or start, and shows the last lines of their output
fixtures
fixture a 'echo a ran'
fixture d 'echo d ran'
for f in b c; do
  # the long files are the biggest, so with two jobs they start first
  fixture "$f" "here=\"\$(dirname \"\$0\")/..\"
echo \"\$\$ \$PPID\" > \"\$here/$f.pids\"
echo '$f line 1'
echo '$f line 2' >&2
: > \"\$here/$f.started\"
sleep 30
echo '$f never gets here'"
done
# gone <file>: the file's process and what runs it are no longer alive,
# within 5 s
gone() {
  local file wrapper n=0
  read -r file wrapper < "$TMP/fx/$1.pids" || return 1
  while { kill -0 "$file" || kill -0 "$wrapper"; } 2> /dev/null && [ "$n" -lt 50 ]; do
    sleep 0.1
    n=$((n + 1))
  done
  ! { kill -0 "$file" || kill -0 "$wrapper"; } 2> /dev/null
}
for sig in TERM INT; do
  rm -f "$TMP/fx/"*.started "$TMP/fx/"*.pids
  launch TEST_JOBS=2
  n=0
  while { [ ! -e "$TMP/fx/b.started" ] || [ ! -e "$TMP/fx/c.started" ]; } && [ "$n" -lt 600 ]; do
    sleep 0.1
    n=$((n + 1))
  done
  check "both long files started ($sig)" test -e "$TMP/fx/b.started" -a -e "$TMP/fx/c.started"
  kill -"$sig" "$(cat "$TMP/runner.pid")"
  await
  want=130
  [ "$sig" = INT ] || want=143
  check "the runner exits $want on $sig" status "$want"
  refute "it does not say all tests passed ($sig)" all_passed
  check "it says some tests failed ($sig)" said 'some tests failed'
  for f in b c; do
    check "$f is named as not finished ($sig)" said "tests/$f.test.sh did not finish"
    check "with its last lines ($f, $sig)" said "$f line 2"
    check "its process is stopped ($f, $sig)" gone "$f"
  done
  for f in a d; do
    check "$f is named as not started ($sig)" said "tests/$f.test.sh did not start"
  done
  refute "it did not wait for the long files ($sig)" said 'never gets here'
done

# --- TEST_JOBS=1 runs one file at a time. Each file holds a lock folder
# while it runs; finding it taken means two files ran at the same time.
fixtures
for f in a b c; do
  fixture "$f" "lock=\"\$(dirname \"\$0\")/../lock\"
mkdir \"\$lock\" 2> /dev/null || { echo 'two files at once'; exit 1; }
sleep 1
rmdir \"\$lock\""
done
runs TEST_JOBS=1
check "with TEST_JOBS=1 no two files run at once" status 0
check "and it passes (jobs 1)" all_passed

# --- more jobs run files at the same time: two files that each wait (up
# to 60 s) for the other to start pass only when they run together
fixtures
rendezvous() { # rendezvous <me> <other>
  fixture "$1" "here=\"\$(dirname \"\$0\")/..\"
: > \"\$here/$1.started\"
i=0
while [ ! -e \"\$here/$2.started\" ] && [ \"\$i\" -lt 600 ]; do sleep 0.1; i=\$((i + 1)); done
[ -e \"\$here/$2.started\" ] || { echo '$1 ran alone'; exit 1; }"
}
rendezvous a b
rendezvous b a
runs TEST_JOBS=2
check "with two jobs two files run at the same time" status 0
check "and it passes (jobs 2)" all_passed

# --- a bad job count is refused before anything runs; an empty one is
# the default
fixtures
fixture a 'echo a ran'
for bad in 0 -1 x 1.5 ' 2' 007; do
  runs TEST_JOBS="$bad"
  check "TEST_JOBS='$bad' is refused" status 2
  refute "and nothing runs (TEST_JOBS='$bad')" said 'a ran'
  check "it names TEST_JOBS ('$bad')" said 'TEST_JOBS'
done
runs TEST_JOBS=
check "an empty TEST_JOBS is the default" status 0

# --- TEST_TIMES=1 adds each file's time on stderr; the log is unchanged
fixtures
fixture a 'echo a ran'
fixture b 'sleep 2; echo b ran'
runs TEST_JOBS=2
cp "$TMP/out" "$TMP/out.plain"
check "without TEST_TIMES no time is printed" test ! -s "$TMP/err"
runs TEST_JOBS=2 TEST_TIMES=1
check "TEST_TIMES=1 still passes" status 0
check "it gives each file's time" \
  test "$(grep -c '^run\.sh: tests/[ab]\.test\.sh took [0-9][0-9]* s$' "$TMP/err")" -eq 2
check "the slow file took at least its sleep" \
  grep -qE '^run\.sh: tests/b\.test\.sh took ([2-9]|[1-9][0-9]+) s$' "$TMP/err"
check "and the log on stdout is the same" cmp -s "$TMP/out.plain" "$TMP/out"

# --- the default job count is half the cores, rounded down, at least
# one, so a run leaves the owner's machine responsive; TEST_JOBS
# overrides it. A fake getconf on PATH gives the core count.
fixtures
fixture a 'echo a ran'
mkdir -p "$TMP/cores"
# jobs_with <cores> [variable=value...]: the job count the runner reports
jobs_with() {
  local n=$1
  shift
  printf '#!/bin/sh\necho %s\n' "$n" > "$TMP/cores/getconf"
  chmod +x "$TMP/cores/getconf"
  runs TEST_TIMES=1 PATH="$TMP/cores:$PATH" "$@"
  sed -n 's/^run\.sh: running \([0-9]*\) files at a time$/\1/p' "$TMP/err"
}
check "8 cores: 4 jobs" test "$(jobs_with 8)" = 4
check "4 cores: 2 jobs" test "$(jobs_with 4)" = 2
check "3 cores: 1 job" test "$(jobs_with 3)" = 1
check "2 cores: 1 job" test "$(jobs_with 2)" = 1
check "1 core: 1 job" test "$(jobs_with 1)" = 1
check "TEST_JOBS overrides the cores" test "$(jobs_with 8 TEST_JOBS=8)" = 8
check "TEST_JOBS=7 with 8 cores: 7 jobs" test "$(jobs_with 8 TEST_JOBS=7)" = 7
check "and the run passes (cores)" status 0

# --- each file runs at niceness 10, or at the runner's own when that is
# already 10 or more. nice -n adds to the runner's niceness, so the
# runner adds only what it lacks: a runner at 10, as when the runner
# runs this file, must not push its files to 19. A fake nice on PATH
# prints a niceness when called alone (or fails, as BSD's does) and,
# called as nice -n <k> <command>..., logs <k> and runs the command. A
# fake ps beside it prints '  3' when asked for the runner's niceness,
# so a runner that read ps before nice gets the wrong number.
fixtures
fixture a 'echo a ran'
fixture b 'echo b ran'
mkdir -p "$TMP/nice"
# fake_nice <niceness | fails>: the fake nice in $TMP/nice
fake_nice() {
  local alone="echo '$1'"
  [ "$1" != fails ] || alone="echo 'usage: nice [-n increment] utility [argument ...]' >&2; exit 1"
  cat > "$TMP/nice/nice" << EOF
#!/bin/sh
if [ "\$#" -eq 0 ]; then $alone; exit; fi
[ "\$1" = -n ] || { echo "fake nice: not -n: \$*" >&2; exit 125; }
echo "\$2" >> "$TMP/nice.log"
shift 2
exec "\$@"
EOF
  chmod +x "$TMP/nice/nice"
}
# fake_ps <answers | fails>: the fake ps in $TMP/nice; called as ps -o
# nice= -p <the runner's PID> it prints '  3', as ps pads it, unless it
# fails; called any other way it fails
fake_ps() {
  local answer="echo '  3'"
  [ "$1" != fails ] || answer='exit 1'
  cat > "$TMP/nice/ps" << EOF
#!/bin/sh
if [ "\$*" = "-o nice= -p \$(cat "$TMP/runner.pid")" ]; then $answer; exit; fi
echo "fake ps: not the runner's niceness: \$*" >&2
exit 1
EOF
  chmod +x "$TMP/nice/ps"
}
# niced_with <what nice alone gives> <what ps gives>: runs the copy with
# the fake nice and ps; $TMP/nice.log then holds the -n of each start
niced_with() {
  fake_nice "$1"
  fake_ps "$2"
  rm -f "$TMP/nice.log"
  runs TEST_JOBS=2 PATH="$TMP/nice:$PATH"
}
# started_with [<k>]: both files started with nice -n <k>, or, with no
# argument, both started without nice
started_with() {
  local want=
  [ "$#" -eq 0 ] || want=$(printf '%s\n%s' "$1" "$1")
  [ "$(cat "$TMP/nice.log" 2> /dev/null)" = "$want" ]
}
niced_with 0 answers
check "niceness 0: the run passes" status 0
check "niceness 0: each file starts with nice -n 10" started_with 10
niced_with 4 answers
check "niceness 4: the run passes" status 0
check "niceness 4: each file starts with nice -n 6" started_with 6
niced_with 10 answers
check "niceness 10: the run passes" status 0
check "niceness 10: the files start without nice, never at 19" started_with
check "niceness 10: and both files ran" said 'b ran'
niced_with 15 answers
check "niceness 15: the run passes" status 0
check "niceness 15: the files start without nice" started_with
niced_with -5 answers
check "niceness -5: the run passes" status 0
check "niceness -5: each file starts with nice -n 15" started_with 15
niced_with fails answers
check "nice alone fails, ps says 3: the run passes" status 0
check "nice alone fails, ps says 3: each file starts with nice -n 7" started_with 7
niced_with fails fails
check "neither nice nor ps gives a number: the run passes" status 0
check "neither nice nor ps gives a number: each file starts with nice -n 10" started_with 10

# With no nice on PATH the files run as before. The PATH is a folder of
# wrappers for only what the runner and these files call, each running
# the real command by its full path.
mkdir -p "$TMP/nonice"
for c in bash cat dirname getconf mkfifo mktemp mv rm sed sleep sort tail wc; do
  p=$(command -v "$c") || continue
  printf '#!/bin/sh\nexec "%s" "$@"\n' "$p" > "$TMP/nonice/$c"
  chmod +x "$TMP/nonice/$c"
done
no_nice() { env PATH="$TMP/nonice" bash -c '! command -v nice' > /dev/null 2>&1; }
check "the trimmed PATH has no nice" no_nice
runs TEST_JOBS=2 PATH="$TMP/nonice"
check "with no nice on PATH the run passes" status 0
check "with no nice on PATH both files ran" test "$(cat "$TMP/out")" = "$(printf '%s\n' \
  'a ran' 'b ran' 'all tests passed')"

# With the real nice a file runs at the larger of 10 and this file's own
# niceness: 0 -> 10 when this file runs alone, 10 -> 10 (not 19) when the
# runner runs it. The fixture reads its niceness as this file does.
# niceness: the niceness of the shell that calls it, from nice alone or
# else ps; empty when neither gives one
niceness() {
  local n
  n=$(nice 2> /dev/null)
  n=${n//[[:space:]]/}
  [[ $n =~ ^-?[0-9]+$ ]] || n=$(ps -o nice= -p "$$" 2> /dev/null)
  n=${n//[[:space:]]/}
  [[ $n =~ ^-?[0-9]+$ ]] || n=
  printf '%s\n' "$n"
}
fixtures
fixture a "$(declare -f niceness)
echo \"niceness: \$(niceness)\""
own=$(niceness)
check "this file reads its own niceness ('$own')" test -n "$own"
want=10
if [ -n "$own" ] && [ "$own" -gt 10 ]; then want=$own; fi
runs TEST_JOBS=1
check "the real nice: the run passes" status 0
check "the real nice: the file runs at niceness $want (this file at '$own', the file at '$(
  sed -n 's/^niceness: //p' "$TMP/out")')" test "$(sed -n 's/^niceness: //p' "$TMP/out")" = "$want"

# --- no test files is not a pass
fixtures
runs
refute "a folder with no test files does not pass" status 0
refute "it does not say all tests passed (no files)" all_passed

finish
