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
# A ticket is named for its place in line and its hook's pid, zero-padded so
# the names sort in arrival order. The place is a number handed out under a
# short lock, so two pushes arriving in the same second still keep the order
# they arrived in. The ticket holds the worktree's name, for the waiting
# message, and its hook's start time. The first TEST_SLOTS tickets run; the
# rest wait. Tickets only ever leave the queue, so a waiting push only moves
# forward.
#
# A ticket whose hook has exited (killed, crashed, closed terminal) is
# removed by whoever finds it, so it never holds a slot. So is one whose pid
# now belongs to a different process: its start time no longer matches. (Git
# Bash's ps cannot report a start time, so there only the pid is checked.) A
# wedged hook that is still alive would hold its slot, so a push waits at most
# TEST_SLOT_WAIT seconds and then runs anyway: a full queue must never block a
# push.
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

# The ticket name for place $1 in line, held by pid $2.
test_slot_ticket_name() {
    printf 't-%010d-%010d' "$1" "$2"
}

# Prints when process $1 started, or nothing where ps cannot say.
_test_slot_started() {
    ps -o lstart= -p "$1" 2>/dev/null | head -1
}

# Takes the queue's lock: a directory, since mkdir is atomic everywhere,
# flock is missing on macOS, and the lock is held for a few commands. One left
# by a hook killed while holding it is broken after a minute. Gives up, with a
# failure, after about 30 seconds.
_test_slot_lock() {
    local lock="$TEST_SLOT_DIR/.lock" tries=0
    while ! mkdir "$lock" 2>/dev/null; do
        if [ -n "$(find "$lock" -maxdepth 0 -mmin +1 2>/dev/null)" ]; then
            rm -rf "$lock"
            continue
        fi
        tries=$((tries + 1))
        if [ "$tries" -ge 300 ]; then
            return 1
        fi
        sleep 0.1
    done
}

# Joins the queue for pid $1, labelled $2, and prints the new ticket's path.
# The place in line comes from a counter and the ticket is written under the
# lock, so the order of the names is the order the pushes joined. The counter
# also starts above every ticket already queued, in case it was lost.
test_slot_enqueue() {
    local pid="$1" label="$2" ticket name place last=0 status=0
    _test_slot_lock || return 1
    last="$(cat "$TEST_SLOT_DIR/sequence" 2>/dev/null || true)"
    case "$last" in ''|*[!0-9]*) last=0 ;; esac
    last=$((10#$last))
    for ticket in "$TEST_SLOT_DIR"/t-*; do
        [ -f "$ticket" ] || continue
        name="${ticket#"$TEST_SLOT_DIR"/t-}"
        place=$((10#${name%%-*}))
        if [ "$place" -gt "$last" ]; then last="$place"; fi
    done
    place=$((last + 1))
    ticket="$TEST_SLOT_DIR/$(test_slot_ticket_name "$place" "$pid")"
    if printf '%s\n' "$place" > "$TEST_SLOT_DIR/sequence" 2>/dev/null \
        && printf '%s\n%s\n' "$label" "$(_test_slot_started "$pid")" > "$ticket" 2>/dev/null; then
        printf '%s' "$ticket"
    else
        status=1
    fi
    rmdir "$TEST_SLOT_DIR/.lock" 2>/dev/null || true
    return "$status"
}

# Removes the tickets of pushes whose hook has exited, or whose pid now
# belongs to a process that started at another time. A name is unique to one
# hook, so removing a stale one's ticket can never touch a live push's.
_test_slot_prune() {
    local ticket name pid recorded current
    for ticket in "$TEST_SLOT_DIR"/t-*; do
        [ -f "$ticket" ] || continue
        name="${ticket##*/}"
        pid="${name##*-}"
        pid="$((10#$pid))"
        if [ "$pid" = "$$" ]; then
            continue
        fi
        if ! kill -0 "$pid" 2>/dev/null; then
            rm -f "$ticket"
            continue
        fi
        recorded="$(sed -n 2p "$ticket" 2>/dev/null || true)"
        if [ -n "$recorded" ]; then
            current="$(_test_slot_started "$pid" || true)"
            if [ -n "$current" ] && [ "$current" != "$recorded" ]; then
                rm -f "$ticket"
            fi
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
    if ! TEST_SLOT_TICKET="$(test_slot_enqueue "$$" "${TEST_SLOT_LABEL:-?}")"; then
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
