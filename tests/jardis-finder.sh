#!/usr/bin/env bash
# Self-check for jardis-finder against a fake jobs folder and a throwaway tmux server.
set -u
S="$(cd "$(dirname "$0")/.." && pwd)/env/.local/scripts/jardis-finder"
T=$(mktemp -d)
export JARDIS_ROOT="$T/root" JARDIS_TMUX="jf-test-$$" TMUX_TMPDIR="$T" JARDIS_PAGER=cat
unset TMUX
trap 'tmux -L "$JARDIS_TMUX" kill-server 2>/dev/null; rm -rf "$T"' EXIT
fail=0
check() { if [[ "$2" == *"$3"* ]]; then echo "ok   $1"; else echo "FAIL $1: $2"; fail=1; fi; }

check "no jobs folder, no server" "$("$S" --list "$T/order0" 2>&1)x" "x"
[[ -z "$("$S" --list "$T/order0" 2>&1)" ]] || fail=1

job() { # id state started task
    mkdir -p "$JARDIS_ROOT/jobs/$1"
    printf '{"repo":"r-%s","started":%s}' "$1" "$3" > "$JARDIS_ROOT/jobs/$1/job.json"
    [[ -n "$2" ]] && echo "$2" > "$JARDIS_ROOT/jobs/$1/state"
    printf '%s\nsecond line\n' "$4" > "$JARDIS_ROOT/jobs/$1/task.md"
}
now=$(date +%s)
job old-done  done        $((now - 90000)) "old task"
job new-done  done        $((now - 60))    "new task"
job busy      working     $((now - 7200))  "busy task"
job asks      needs-input $((now - 9000))  "asks task"
job cut       working     $((now - 30))    "cut task"
mkdir -p "$JARDIS_ROOT/jobs/half" "$JARDIS_ROOT/jobs/nojson"
printf '{"repo":' > "$JARDIS_ROOT/jobs/half/job.json"
echo "the answer" > "$JARDIS_ROOT/jobs/old-done/result.md"
tmux -L "$JARDIS_TMUX" -f /dev/null new-session -d -s busy 'echo LIVE-SCREEN; sleep 60'
tmux -L "$JARDIS_TMUX" new-session -d -s asks 'sleep 60'
sleep 0.5

out=$("$S" --list "$T/order" 2>&1)
check "order" "$(cut -f1 <<<"$out" | tr '\n' ' ')" "asks busy cut new-done old-done half "
check "cut off shows failed" "$(grep '^cut' <<<"$out")" "failed"
check "state not written" "$(cat "$JARDIS_ROOT/jobs/cut/state")" "working"
check "row" "$(grep '^old-done' <<<"$out")" "r-old-done         1d  old task"
check "half-written job" "$(grep '^half' <<<"$out")" "(no task)"
check "live preview" "$("$S" --preview busy)" "LIVE-SCREEN"
check "ended preview" "$("$S" --preview old-done)" "the answer"
check "no result" "$("$S" --preview cut)" "(ended, no result)"

echo needs-input > "$JARDIS_ROOT/jobs/old-done/state"; tmux -L "$JARDIS_TMUX" new-session -d -s old-done 'sleep 60'
job later done $now "later task"
out=$("$S" --list "$T/order")
check "refresh keeps order, appends new" "$(cut -f1 <<<"$out" | tr '\n' ' ')" "asks busy cut new-done old-done half later "
check "refresh updates state" "$(grep '^old-done' <<<"$out")" "needs-input"
tmux -L "$JARDIS_TMUX" kill-session -t =old-done

mkdir "$T/bin"; printf '#!/bin/sh\necho "error: usage" >&2; exit 1\n' > "$T/bin/jardis-worker"; chmod +x "$T/bin/jardis-worker"
out=$(PATH="$T/bin:$PATH" "$S" --open old-done 2>&1)
check "old worker message" "$out" "too old to reopen"
check "old worker shows result" "$out" "the answer"
exit $fail
