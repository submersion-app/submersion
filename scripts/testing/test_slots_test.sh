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

# Writes a ticket for pid $2 that arrived at epoch $3, labelled $4.
add_ticket() {
    printf '%s\n' "$4" > "$1/$(test_slot_ticket_name "$3" "$2")"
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
add_ticket "$TEST_SLOT_DIR" "$live" "$(($(now) - 60))" 'other-worktree'
claim_test_slot > /dev/null
if [ "$TEST_SLOT_AHEAD" -eq 1 ] && [ -f "$TEST_SLOT_TICKET" ]; then
    pass 'a free slot beside a running push is taken at once, counting the runner'
else
    fail 'a free slot beside a running push is taken at once, counting the runner' \
        "ahead=$TEST_SLOT_AHEAD ticket=$TEST_SLOT_TICKET"
fi

# --- Releasing removes only this push's ticket --------------------------------

release_test_slot
remaining="$(ls "$TEST_SLOT_DIR")"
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
add_ticket "$TEST_SLOT_DIR" "$gone" "$(($(now) - 60))" 'crashed-worktree'
started="$(now)"
claim_test_slot > /dev/null
elapsed=$(($(now) - started))
if [ "$TEST_SLOT_AHEAD" -eq 0 ] && [ "$elapsed" -le 1 ] \
    && [ ! -e "$TEST_SLOT_DIR/$(test_slot_ticket_name "$(($(now) - 60))" "$gone")" ] \
    && ! compgen -G "$TEST_SLOT_DIR/t-*-$(printf '%010d' "$gone")" > /dev/null; then
    pass 'a ticket whose push has exited is cleared, not waited on'
else
    fail 'a ticket whose push has exited is cleared, not waited on' \
        "ahead=$TEST_SLOT_AHEAD after ${elapsed}s; queue: $(ls "$TEST_SLOT_DIR")"
fi
release_test_slot
rm -rf "$TEST_SLOT_DIR"

# --- A push that arrived later does not count as ahead ------------------------

new_queue
TEST_SLOTS=1
start_live 30
add_ticket "$TEST_SLOT_DIR" "$live" "$(($(now) + 60))" 'later-worktree'
claim_test_slot > /dev/null
if [ "$TEST_SLOT_AHEAD" -eq 0 ]; then
    pass 'a push that arrived later does not count as ahead'
else
    fail 'a push that arrived later does not count as ahead' "ahead=$TEST_SLOT_AHEAD"
fi
release_test_slot
rm -rf "$TEST_SLOT_DIR"

# --- A full queue waits until a runner finishes ------------------------------

new_queue
TEST_SLOTS=1
start_live 2
add_ticket "$TEST_SLOT_DIR" "$live" "$(($(now) - 60))" 'busy-worktree'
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
add_ticket "$TEST_SLOT_DIR" "$live" "$(($(now) - 60))" 'wedged-worktree'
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
