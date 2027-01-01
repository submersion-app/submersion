// Issue #5294: every download ends with one line that says where its time
// went. A Mares Genius took eight minutes a dive over Bluetooth, and nothing
// in the exported log could tell lost replies from a slow computer.
//
// Includes libdc_download.c to reach the static bridge functions, which
// every byte of a download goes through on every platform.
#include <assert.h>
#include <stdio.h>
#include <string.h>

#include "libdc_download.c"

typedef struct {
    int status;            // what the next read returns
    size_t count;          // bytes the next read reports
    unsigned int wait_ms;  // how long it takes
} script_t;

static int scripted_read(void *userdata, void *data, size_t size,
                         size_t *actual) {
    script_t *script = (script_t *)userdata;
    if (script->wait_ms > 0) {
        bridge_io_t clock;
        memset(&clock, 0, sizeof(clock));
        bridge_sleep(&clock, script->wait_ms);
    }
    assert(script->count <= size);
    memset(data, 0x5A, script->count);
    *actual = script->count;
    return script->status;
}

static int scripted_write(void *userdata, const void *data, size_t size,
                          size_t *actual) {
    (void)userdata; (void)data;
    *actual = size;
    return LIBDC_STATUS_SUCCESS;
}

static int slow_poll(void *userdata, int timeout) {
    (void)userdata; (void)timeout;
    bridge_io_t clock;
    memset(&clock, 0, sizeof(clock));
    bridge_sleep(&clock, 40);
    return LIBDC_STATUS_SUCCESS;
}

static bridge_io_t make_bridge(script_t *script) {
    bridge_io_t io;
    memset(&io, 0, sizeof(io));
    io.callbacks.read = scripted_read;
    io.callbacks.write = scripted_write;
    io.callbacks.userdata = script;
    return io;
}

static void test_the_line_says_where_the_time_went(void) {
    libdc_transfer_stats_t stats;
    memset(&stats, 0, sizeof(stats));
    stats.reads = 573;
    stats.read_timeouts = 61;
    stats.bytes_read = 15000;
    stats.writes = 120;
    stats.bytes_written = 240;
    stats.read_us = 190040000ULL;
    stats.slowest_reply_us = 250000ULL;
    stats.write_us = 1200000ULL;
    stats.pause_us = 61000000ULL;
    char line[256];
    libdc_describe_transfer(&stats, 2, 252960000ULL, line, sizeof(line));
    assert(strcmp(line,
                  "Transfer: 2 dives in 253.0 s; 573 reads (15000 bytes, "
                  "61 timed out) took 190.0 s, slowest reply 0.3 s; "
                  "120 writes (240 bytes) took 1.2 s; "
                  "pauses 61.0 s") == 0);
    printf("PASS: test_the_line_says_where_the_time_went\n");
}

static void test_null_or_empty_buffer_is_ignored(void) {
    libdc_transfer_stats_t stats;
    memset(&stats, 0, sizeof(stats));
    libdc_describe_transfer(&stats, 0, 0, NULL, 16);
    char line[4] = "abc";
    libdc_describe_transfer(&stats, 0, 0, line, 0);
    assert(strcmp(line, "abc") == 0);
    libdc_describe_transfer(NULL, 0, 0, line, sizeof(line));
    assert(strcmp(line, "") == 0);
    printf("PASS: test_null_or_empty_buffer_is_ignored\n");
}

static void test_replies_and_timeouts_are_told_apart(void) {
    script_t script = {LIBDC_STATUS_SUCCESS, 20, 0};
    bridge_io_t io = make_bridge(&script);
    unsigned char buffer[32];
    size_t actual = 0;
    assert(bridge_read(&io, buffer, sizeof(buffer), &actual) ==
           DC_STATUS_SUCCESS);
    assert(actual == 20);

    // The longest wait is the timeout, and it is not a reply.
    script = (script_t){LIBDC_STATUS_TIMEOUT, 0, 60};
    assert(bridge_read(&io, buffer, sizeof(buffer), &actual) ==
           DC_STATUS_TIMEOUT);
    assert(actual == 0);

    assert(io.stats.reads == 2);
    assert(io.stats.read_timeouts == 1);
    assert(io.stats.bytes_read == 20);
    assert(io.stats.read_us >= 50000);
    assert(io.stats.slowest_reply_us < io.stats.read_us);
    printf("PASS: test_replies_and_timeouts_are_told_apart\n");
}

static void test_the_slowest_reply_is_kept(void) {
    script_t script = {LIBDC_STATUS_SUCCESS, 4, 40};
    bridge_io_t io = make_bridge(&script);
    unsigned char buffer[4];
    size_t actual = 0;
    bridge_read(&io, buffer, sizeof(buffer), &actual);
    unsigned long long slowest = io.stats.slowest_reply_us;
    assert(slowest >= 30000);
    script.wait_ms = 0;
    bridge_read(&io, buffer, sizeof(buffer), &actual);
    assert(io.stats.slowest_reply_us == slowest);
    printf("PASS: test_the_slowest_reply_is_kept\n");
}

static void test_writes_and_pauses_are_counted(void) {
    script_t script = {LIBDC_STATUS_SUCCESS, 0, 0};
    bridge_io_t io = make_bridge(&script);
    const unsigned char command[2] = {0xAC, 0x09};
    // Drivers may leave out the byte count.
    assert(bridge_write(&io, command, sizeof(command), NULL) ==
           DC_STATUS_SUCCESS);
    assert(bridge_sleep(&io, 40) == DC_STATUS_SUCCESS);
    assert(io.stats.writes == 1);
    assert(io.stats.bytes_written == 2);
    assert(io.stats.pause_us >= 30000);
    assert(io.stats.read_us == 0);
    printf("PASS: test_writes_and_pauses_are_counted\n");
}

// Some transports wait for the reply in poll, and the read then returns at
// once: that wait belongs to reading.
static void test_waiting_in_poll_counts_as_reading(void) {
    script_t script = {LIBDC_STATUS_SUCCESS, 0, 0};
    bridge_io_t io = make_bridge(&script);
    io.callbacks.poll = slow_poll;
    assert(bridge_poll(&io, 1000) == DC_STATUS_SUCCESS);
    assert(io.stats.read_us >= 30000);
    assert(io.stats.reads == 0);
    printf("PASS: test_waiting_in_poll_counts_as_reading\n");
}

static void test_empty_transfers_are_not_counted(void) {
    script_t script = {LIBDC_STATUS_SUCCESS, 0, 0};
    bridge_io_t io = make_bridge(&script);
    size_t actual = 0;
    bridge_read(&io, NULL, 0, &actual);
    bridge_write(&io, NULL, 0, &actual);
    assert(io.stats.reads == 0);
    assert(io.stats.writes == 0);
    printf("PASS: test_empty_transfers_are_not_counted\n");
}

int main(void) {
    test_the_line_says_where_the_time_went();
    test_null_or_empty_buffer_is_ignored();
    test_replies_and_timeouts_are_told_apart();
    test_the_slowest_reply_is_kept();
    test_writes_and_pauses_are_counted();
    test_waiting_in_poll_counts_as_reading();
    test_empty_transfers_are_not_counted();
    printf("All transfer stats tests passed.\n");
    return 0;
}
