#!/bin/bash
#
# A first-come, first-served queue that lets only a few pre-push hooks run
# their tests at once on one machine. Source it, set the inputs, then call
# claim_test_slot before the test run and release_test_slot after it.
#
# Why: every worktree's hook sized its test run for a machine it had to
# itself. Eight pushes after a merge wave from main ran 46 flutter_tester
# processes at a load average of 53 on 18 cores, each hook took 30 minutes or
# more, and every other git command on the laptop crawled behind them.
#
# The queue is a directory of ticket files, one per waiting or running push,
# kept in the repository's common git directory so every worktree shares it.
# A ticket is named for its arrival time and its hook's pid, zero-padded so
# the names sort in arrival order, and holds the worktree's name for the
# waiting message. The first TEST_SLOTS tickets run; the rest wait. Tickets
# only ever leave the queue, so a waiting push only moves forward.
#
# A ticket whose hook has exited (killed, crashed, closed terminal) is
# removed by whoever finds it, so it never holds a slot. A wedged hook that is
# still alive would, so a push waits at most TEST_SLOT_WAIT seconds and then
# runs anyway: a full queue must never block a push.
#
# Inputs:
#   TEST_SLOT_DIR    the queue directory
#   TEST_SLOTS       how many pushes may run tests at once
#   TEST_SLOT_WAIT   the longest a push waits, in seconds
#   TEST_SLOT_POLL   seconds between checks while waiting (default 5)
#   TEST_SLOT_LABEL  this push's name in other pushes' waiting messages
# Outputs:
#   TEST_SLOT_TICKET  this push's ticket, empty when it has none
#   TEST_SLOT_AHEAD   how many pushes were running tests when this one began
#
# The outputs are read by the caller, which shellcheck cannot see.
# shellcheck disable=SC2034

# The ticket name for a push that arrived at epoch $1 from pid $2.
test_slot_ticket_name() {
    printf 't-%010d-%010d' "$1" "$2"
}

# Removes the tickets of pushes whose hook has exited. A name is unique to
# one process, so removing a dead one's ticket can never touch a live push's.
_test_slot_prune() {
    local ticket name pid
    for ticket in "$TEST_SLOT_DIR"/t-*; do
        [ -f "$ticket" ] || continue
        name="${ticket##*/}"
        pid="${name##*-}"
        pid="$((10#$pid))"
        if [ "$pid" != "$$" ] && ! kill -0 "$pid" 2>/dev/null; then
            rm -f "$ticket"
        fi
    done
}

# Prints the tickets in arrival order, one name per line.
_test_slot_queue() {
    local ticket
    for ticket in "$TEST_SLOT_DIR"/t-*; do
        [ -f "$ticket" ] && printf '%s\n' "${ticket##*/}"
    done | LC_ALL=C sort
}

# Prints how many tickets are ahead of this push's.
_test_slot_rank() {
    local own="${TEST_SLOT_TICKET##*/}"
    _test_slot_queue | awk -v own="$own" '$0 == own { print NR - 1; found = 1; exit }
        END { if (!found) print 0 }'
}

# Prints the worktree names of the first $1 tickets, comma-separated.
_test_slot_runners() {
    local name labels=''
    while IFS= read -r name; do
        labels="${labels:+$labels, }$(head -1 "$TEST_SLOT_DIR/$name" 2>/dev/null || printf '?')"
    done <<< "$(_test_slot_queue | head -n "$1")"
    printf '%s' "$labels"
}

claim_test_slot() {
    local poll="${TEST_SLOT_POLL:-5}" started now rank waited announced=0

    TEST_SLOT_TICKET=''
    TEST_SLOT_AHEAD=0
    if ! mkdir -p "$TEST_SLOT_DIR" 2>/dev/null; then
        echo "Could not open the test queue at $TEST_SLOT_DIR; running without it." >&2
        return 0
    fi

    started="$(date +%s)"
    TEST_SLOT_TICKET="$TEST_SLOT_DIR/$(test_slot_ticket_name "$started" "$$")"
    if ! printf '%s\n' "${TEST_SLOT_LABEL:-?}" > "$TEST_SLOT_TICKET" 2>/dev/null; then
        echo "Could not join the test queue at $TEST_SLOT_DIR; running without it." >&2
        TEST_SLOT_TICKET=''
        return 0
    fi

    while :; do
        _test_slot_prune
        rank="$(_test_slot_rank)"
        if [ "$rank" -lt "$TEST_SLOTS" ]; then
            TEST_SLOT_AHEAD="$rank"
            if [ "$announced" = "1" ]; then
                echo "   Got a test slot after $(($(date +%s) - started))s."
            fi
            return 0
        fi
        now="$(date +%s)"
        waited=$((now - started))
        if [ "$waited" -ge "$TEST_SLOT_WAIT" ]; then
            echo "Waited ${waited}s for a test slot; running anyway (TEST_SLOT_WAIT=${TEST_SLOT_WAIT})."
            echo "   Still running: $(_test_slot_runners "$TEST_SLOTS")"
            TEST_SLOT_AHEAD="$rank"
            return 0
        fi
        if [ "$announced" = "0" ]; then
            echo "Waiting for a test slot: ${TEST_SLOTS} other push(es) are running tests"
            echo "   ($(_test_slot_runners "$TEST_SLOTS"))."
            echo "   ${rank} push(es) ahead of this one. TEST_SLOTS=N changes how many run at once."
            announced=1
        fi
        sleep "$poll"
    done
}

release_test_slot() {
    if [ -n "${TEST_SLOT_TICKET:-}" ]; then
        rm -f "$TEST_SLOT_TICKET"
        TEST_SLOT_TICKET=''
    fi
}
