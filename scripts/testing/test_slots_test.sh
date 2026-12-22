#!/bin/bash
#
# Tests for scripts/testing/test_slots.sh, the queue that lets only a few
# pre-push hooks run their tests at once on one machine.
#
# Live holders are background `sleep` processes and dead ones are processes
# that have already exited, so no Flutter toolchain is needed.
#
# Usage: bash scripts/testing/test_slots_test.sh

# The TEST_SLOT_* settings are read by the sourced helper.
# shellcheck disable=SC2034

set -u

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=test_slots.sh
. "$REPO_ROOT/scripts/testing/test_slots.sh"

failures=0
pass() { printf 'ok   - %s\n' "$1"; }
fail() {
    printf 'FAIL - %s\n' "$1"
    if [ -n "${2:-}" ]; then
        printf '       %s\n' "$2"
    fi
    failures=$((failures + 1))
}

live_pids=()
cleanup() {
    local pid
    for pid in "${live_pids[@]+"${live_pids[@]}"}"; do
        kill "$pid" 2>/dev/null
    done
}
trap cleanup EXIT

# Starts a process that stays alive for $1 seconds; its pid is in $live.
start_live() {
    sleep "$1" &
    live=$!
    live_pids+=("$live")
}

# A pid that no longer belongs to any process.
dead_pid() {
    (exit 0) &
    local pid=$!
    wait "$pid"
    printf '%s' "$pid"
}

# Queues pid $1, labelled $2, the way a hook joins the queue.
add_ticket() {
    test_slot_enqueue "$1" "$2" > /dev/null
}

# A fresh queue directory and settings for one case. Claims run in this shell,
# as they do in the hook, so $$ is the claimant.
new_queue() {
    TEST_SLOT_DIR="$(mktemp -d)"
    TEST_SLOTS=2
    TEST_SLOT_WAIT=30
    TEST_SLOT_POLL=1
    TEST_SLOT_LABEL='this-worktree'
    TEST_SLOT_TICKET=''
}

now() { date +%s; }

# --- An empty queue gives a turn at once -------------------------------------

new_queue
output="$(claim_test_slot; printf 'ahead=%s ticket=%s' "$TEST_SLOT_AHEAD" "$TEST_SLOT_TICKET")"
case "$output" in
    *'ahead=0 ticket='"$TEST_SLOT_DIR"/t-*)
        pass 'an empty queue gives a turn at once, with nobody ahead'
        ;;
    *)
        fail 'an empty queue gives a turn at once, with nobody ahead' "$output"
        ;;
esac
rm -rf "$TEST_SLOT_DIR"

# --- A free slot beside a running push is taken at once, and counts it ------

new_queue
start_live 30
add_ticket "$live" 'other-worktree'
claim_test_slot > /dev/null
if [ "$TEST_SLOT_AHEAD" -eq 1 ] && [ -f "$TEST_SLOT_TICKET" ]; then
    pass 'a free slot beside a running push is taken at once, counting the runner'
else
    fail 'a free slot beside a running push is taken at once, counting the runner' \
        "ahead=$TEST_SLOT_AHEAD ticket=$TEST_SLOT_TICKET"
fi

# --- Releasing removes only this push's ticket --------------------------------

release_test_slot
remaining="$(cd "$TEST_SLOT_DIR" && compgen -G 't-*')"
if [ -z "$TEST_SLOT_TICKET" ] && [ "$(printf '%s\n' "$remaining" | grep -c .)" -eq 1 ] \
    && [ "$(printf '%s\n' "$remaining" | grep -c "$(printf '%010d' "$live")\$")" -eq 1 ]; then
    pass 'releasing removes only this push'"'"'s ticket'
else
    fail 'releasing removes only this push'"'"'s ticket' "left: $remaining"
fi
rm -rf "$TEST_SLOT_DIR"

# --- A ticket whose push has exited is cleared, not waited on ----------------

new_queue
TEST_SLOTS=1
gone="$(dead_pid)"
add_ticket "$gone" 'crashed-worktree'
started="$(now)"
claim_test_slot > /dev/null
elapsed=$(($(now) - started))
if [ "$TEST_SLOT_AHEAD" -eq 0 ] && [ "$elapsed" -le 1 ] \
    && ! compgen -G "$TEST_SLOT_DIR/t-*-$(printf '%010d' "$gone")" > /dev/null; then
    pass 'a ticket whose push has exited is cleared, not waited on'
else
    fail 'a ticket whose push has exited is cleared, not waited on' \
        "ahead=$TEST_SLOT_AHEAD after ${elapsed}s; queue: $(ls "$TEST_SLOT_DIR")"
fi
release_test_slot
rm -rf "$TEST_SLOT_DIR"

# --- Pushes in the same second keep the order they joined, whatever the pids -

# The parent shell is alive, ours, and has a lower pid than this one, so a
# queue ordered by pid within a second would put it first.
new_queue
TEST_SLOT_TICKET="$(test_slot_enqueue "$$" 'this-worktree')"
add_ticket "$PPID" 'later-worktree'
_test_slot_prune
rank="$(_test_slot_rank)"
if [ "$PPID" -lt "$$" ] && [ "$rank" -eq 0 ] \
    && [ "$(compgen -G "$TEST_SLOT_DIR/t-*" | wc -l | tr -d ' ')" -eq 2 ]; then
    pass 'a push that joined later counts behind, even with a lower pid'
else
    fail 'a push that joined later counts behind, even with a lower pid' \
        "ppid=$PPID pid=$$ rank=$rank queue: $(ls "$TEST_SLOT_DIR")"
fi
release_test_slot
rm -rf "$TEST_SLOT_DIR"

# --- A lost counter still puts a new push behind the queued ones -------------

new_queue
TEST_SLOTS=1
TEST_SLOT_WAIT=1
start_live 30
add_ticket "$live" 'queued-worktree'
rm -f "$TEST_SLOT_DIR/sequence"
claim_test_slot > /dev/null
if [ "$TEST_SLOT_AHEAD" -eq 1 ]; then
    pass 'a lost counter still puts a new push behind the queued ones'
else
    fail 'a lost counter still puts a new push behind the queued ones' "ahead=$TEST_SLOT_AHEAD"
fi
release_test_slot
rm -rf "$TEST_SLOT_DIR"

# --- A ticket whose pid now belongs to another process is cleared ------------

# A hook killed outright leaves its ticket, and its pid can later go to an
# unrelated process. The recorded start time no longer matches that process.
new_queue
TEST_SLOTS=1
start_live 30
add_ticket "$live" 'killed-worktree'
reused="$(compgen -G "$TEST_SLOT_DIR/t-*-$(printf '%010d' "$live")")"
printf 'killed-worktree\nMon Jan  1 00:00:00 2001\n' > "$reused"
started="$(now)"
claim_test_slot > /dev/null
if [ -z "$(_test_slot_started "$live")" ]; then
    pass 'a ticket whose pid now belongs to another process is cleared (skipped: ps has no start time here)'
elif [ "$TEST_SLOT_AHEAD" -eq 0 ] && [ ! -e "$reused" ] && [ $(($(now) - started)) -le 1 ]; then
    pass 'a ticket whose pid now belongs to another process is cleared'
else
    fail 'a ticket whose pid now belongs to another process is cleared' \
        "ahead=$TEST_SLOT_AHEAD; queue: $(ls "$TEST_SLOT_DIR")"
fi
release_test_slot
rm -rf "$TEST_SLOT_DIR"

# --- A full queue waits until a runner finishes ------------------------------

new_queue
TEST_SLOTS=1
start_live 2
add_ticket "$live" 'busy-worktree'
started="$(now)"
output="$(claim_test_slot; printf 'ahead=%s' "$TEST_SLOT_AHEAD")"
elapsed=$(($(now) - started))
case "$output" in
    *'busy-worktree'*'ahead=0')
        if [ "$elapsed" -ge 1 ] && [ "$elapsed" -lt 30 ]; then
            pass 'a full queue waits, naming the runner, until it finishes'
        else
            fail 'a full queue waits, naming the runner, until it finishes' \
                "took ${elapsed}s: $output"
        fi
        ;;
    *)
        fail 'a full queue waits, naming the runner, until it finishes' "$output"
        ;;
esac
rm -rf "$TEST_SLOT_DIR"

# --- A wait past TEST_SLOT_WAIT runs anyway, so a wedged push cannot block ----

new_queue
TEST_SLOTS=1
TEST_SLOT_WAIT=2
start_live 60
add_ticket "$live" 'wedged-worktree'
started="$(now)"
output="$(claim_test_slot; printf 'ahead=%s' "$TEST_SLOT_AHEAD")"
elapsed=$(($(now) - started))
case "$output" in
    *'wedged-worktree'*'running anyway'*'ahead=1')
        if [ "$elapsed" -ge 2 ] && [ "$elapsed" -lt 10 ]; then
            pass 'a wait past TEST_SLOT_WAIT runs anyway, counting the runners'
        else
            fail 'a wait past TEST_SLOT_WAIT runs anyway, counting the runners' \
                "took ${elapsed}s: $output"
        fi
        ;;
    *)
        fail 'a wait past TEST_SLOT_WAIT runs anyway, counting the runners' "$output"
        ;;
esac
rm -rf "$TEST_SLOT_DIR"

# --- A push whose wait is already up still says it is waiting ----------------

# The clock starts before the queue is joined and counts whole seconds, so on
# a slow machine the first look can already be past TEST_SLOT_WAIT. A wait of
# zero is that case every time: the push must still say why it held before it
# says it ran anyway. The announcement must open the output, and the push must
# still count the wedged runner ahead of it.
new_queue
TEST_SLOTS=1
TEST_SLOT_WAIT=0
start_live 60
add_ticket "$live" 'wedged-worktree'
output="$(claim_test_slot; printf 'ahead=%s' "$TEST_SLOT_AHEAD")"
case "$output" in
    'Waiting for a test slot'*'wedged-worktree'*'running anyway'*'ahead=1')
        pass 'a wait already up still announces itself before running anyway'
        ;;
    *)
        fail 'a wait already up still announces itself before running anyway' \
            "$output"
        ;;
esac
rm -rf "$TEST_SLOT_DIR"

# --- A timed-out push splits isolates only with the pushes running tests ------

# With one slot, one wedged runner and another push waiting ahead, only the
# runner is using the machine; the waiting push must not count.
new_queue
TEST_SLOTS=1
TEST_SLOT_WAIT=1
start_live 60
add_ticket "$live" 'wedged-worktree'
start_live 60
add_ticket "$live" 'waiting-worktree'
claim_test_slot > /dev/null
if [ "$TEST_SLOT_AHEAD" -eq 1 ]; then
    pass 'a timed-out push counts only the pushes running tests'
else
    fail 'a timed-out push counts only the pushes running tests' "ahead=$TEST_SLOT_AHEAD"
fi
release_test_slot
rm -rf "$TEST_SLOT_DIR"

# --- A lock left by a killed hook is broken after a minute -------------------

new_queue
mkdir "$TEST_SLOT_DIR/.lock"
touch -t 202601010000 "$TEST_SLOT_DIR/.lock"
started="$(now)"
claim_test_slot > /dev/null
if [ -n "$TEST_SLOT_TICKET" ] && [ -f "$TEST_SLOT_TICKET" ] \
    && [ ! -e "$TEST_SLOT_DIR/.lock" ] && [ $(($(now) - started)) -le 2 ]; then
    pass 'a lock left by a killed hook is broken, and the push joins the queue'
else
    fail 'a lock left by a killed hook is broken, and the push joins the queue' \
        "ticket=[$TEST_SLOT_TICKET] after $(($(now) - started))s; dir: $(ls -a "$TEST_SLOT_DIR")"
fi
release_test_slot
rm -rf "$TEST_SLOT_DIR"

# --- A lock taken since it was found old is never broken ---------------------

# Two waiters can both find the same old lock. Once the first has broken it
# and taken a new one, the second must leave the new one alone.
new_queue
mkdir "$TEST_SLOT_DIR/.lock"
_test_slot_break_stale_lock
if [ -d "$TEST_SLOT_DIR/.lock" ] && [ ! -e "$TEST_SLOT_DIR/.lock-break" ]; then
    pass 'a fresh lock is never broken'
else
    fail 'a fresh lock is never broken' "dir: $(ls -a "$TEST_SLOT_DIR")"
fi
# Another waiter is mid-break: this one backs off rather than break too.
touch -t 202601010000 "$TEST_SLOT_DIR/.lock"
mkdir "$TEST_SLOT_DIR/.lock-break"
_test_slot_break_stale_lock
if [ -d "$TEST_SLOT_DIR/.lock" ] && [ -d "$TEST_SLOT_DIR/.lock-break" ]; then
    pass 'a waiter leaves an old lock to the one already breaking it'
else
    fail 'a waiter leaves an old lock to the one already breaking it' "dir: $(ls -a "$TEST_SLOT_DIR")"
fi
rm -rf "$TEST_SLOT_DIR"

# --- A queue that cannot be written never blocks the push ---------------------

new_queue
blocked="$TEST_SLOT_DIR/not-a-dir"
printf 'file\n' > "$blocked"
TEST_SLOT_DIR="$blocked/queue"
if output="$(claim_test_slot 2>&1; printf 'ahead=%s ticket=[%s]' "$TEST_SLOT_AHEAD" "$TEST_SLOT_TICKET")"; then
    case "$output" in
        *'ahead=0 ticket=[]')
            pass 'a queue that cannot be written lets the push run, without a ticket'
            ;;
        *)
            fail 'a queue that cannot be written lets the push run, without a ticket' "$output"
            ;;
    esac
else
    fail 'a queue that cannot be written lets the push run, without a ticket' \
        "claim failed: $output"
fi
rm -rf "$(dirname "$blocked")"

# --- Summary ---------------------------------------------------------------

if [ "$failures" -eq 0 ]; then
    printf '\nAll test slot tests passed.\n'
    exit 0
fi

printf '\n%d test slot test(s) failed.\n' "$failures"
exit 1
