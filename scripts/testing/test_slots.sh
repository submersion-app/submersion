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

# True when directory $1 was last changed over a minute ago.
_test_slot_is_old() {
    [ -n "$(find "$1" -maxdepth 0 -mmin +1 2>/dev/null)" ]
}

# Breaks the queue's lock when it is over a minute old: one left by a hook
# killed while holding it, since it is only ever held for a few commands.
# Two waiters can find the same old lock, and the slower one must not remove
# the new lock the faster one has taken since. So breaking takes a second
# lock first and checks the age again while holding it; a lock taken since is
# never a minute old. A waiter that finds the breaker taken leaves the break
# to its holder. A breaker left by a hook killed in its two commands is never
# broken: pushes then skip the queue after the usual wait rather than risk it.
_test_slot_break_stale_lock() {
    local lock="$TEST_SLOT_DIR/.lock" breaker="$TEST_SLOT_DIR/.lock-break"
    _test_slot_is_old "$lock" || return 0
    mkdir "$breaker" 2>/dev/null || return 0
    if _test_slot_is_old "$lock"; then
        rm -rf "$lock"
    fi
    rmdir "$breaker" 2>/dev/null || true
}

# Takes the queue's lock: a directory, since mkdir is atomic everywhere and
# flock is missing on macOS. Gives up, with a failure, after about 30 seconds.
_test_slot_lock() {
    local lock="$TEST_SLOT_DIR/.lock" tries=0
    while ! mkdir "$lock" 2>/dev/null; do
        _test_slot_break_stale_lock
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
        # Said before the timeout is checked: the clock started before the
        # queue was joined and counts whole seconds, so the first look can
        # already be past TEST_SLOT_WAIT, and a push that runs anyway should
        # still have said why it held.
        if [ "$announced" = "0" ]; then
            echo "Waiting for a test slot: ${TEST_SLOTS} other push(es) are running tests"
            echo "   ($(_test_slot_runners "$TEST_SLOTS"))."
            echo "   ${rank} push(es) ahead of this one. TEST_SLOTS=N changes how many run at once."
            announced=1
        fi
        now="$(date +%s)"
        waited=$((now - started))
        if [ "$waited" -ge "$TEST_SLOT_WAIT" ]; then
            echo "Waited ${waited}s for a test slot; running anyway (TEST_SLOT_WAIT=${TEST_SLOT_WAIT})."
            echo "   Still running: $(_test_slot_runners "$TEST_SLOTS")"
            # Only the first TEST_SLOTS tickets are running tests; the rest
            # ahead are waiting too, and use no isolates.
            TEST_SLOT_AHEAD="$TEST_SLOTS"
            return 0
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
