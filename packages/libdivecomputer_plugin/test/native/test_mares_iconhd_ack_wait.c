// Issue #5879: the Mares Icon HD family waits for the ACK that starts every
// reply by reading one byte at a time. A serial port that keeps sending bytes
// that are not the ACK (line noise, an IR cable picking up ambient light, the
// wrong port in a multi-port probe) kept that loop running for as long as the
// bytes kept coming, with no way to cancel it, and logged a warning for every
// byte. These tests drive the real mares_iconhd.c through the wrapper over a
// scripted serial iostream.
#include <assert.h>
#include <stdio.h>
#include <string.h>

#include "libdc_wrapper.h"

// Mirrors MAXGARBAGE and MAXRETRIES in mares_iconhd.c (patch 0018): a packet
// gives up after this many bytes that are not the ACK, and a transfer makes
// MAXRETRIES + 1 attempts.
#define MAX_STRAY_BYTES 8192
#define ATTEMPTS 5

// Reads served before the fake gives up with an I/O error. Far above what the
// capped loop can consume, so a loop that never ends fails the assertions
// instead of hanging the test run.
#define READ_BUDGET 100000

#define ACK 0xAA
#define END 0xEA
#define XOR 0xA5
#define CMD_VERSION 0xC2
#define CMD_READ 0xE7
#define VERSION_SIZE 140

typedef struct {
    // Bytes queued for the next reads.
    unsigned char queue[512];
    size_t queue_len;
    size_t queue_pos;
    // Bytes that are not the ACK sent ahead of the version reply.
    size_t stray_before_version;
    // Answer the version command at all; 0 = noise from the start.
    int answer_version;
    // When the queue is empty: 1 = noise bytes, 0 = an I/O error.
    int noise_when_empty;
    // Cancel the session after this many noise bytes; 0 = never.
    size_t cancel_after_noise;
    libdc_download_session_t *session;
    size_t reads;
    size_t noise_reads;
    int saw_read_command;
} fake_io_t;

typedef struct {
    int header_warnings;
    int skipped_lines;
    int gave_up_lines;
} log_counts_t;

static log_counts_t g_logs;

static void count_log(int level, const char *message, void *userdata) {
    (void)userdata;
    if (message == NULL) return;
    if (level == 2 && strstr(message, "Unexpected packet header byte")) {
        g_logs.header_warnings++;
    }
    if (strstr(message, "unexpected bytes before the packet header")) {
        g_logs.skipped_lines++;
    }
    if (strstr(message, "No packet header after")) {
        g_logs.gave_up_lines++;
    }
}

static void enqueue(fake_io_t *io, const unsigned char *data, size_t size) {
    assert(io->queue_len + size <= sizeof(io->queue));
    memcpy(io->queue + io->queue_len, data, size);
    io->queue_len += size;
}

static int fake_write(void *userdata, const void *data, size_t size,
                      size_t *actual) {
    fake_io_t *io = (fake_io_t *)userdata;
    const unsigned char *bytes = (const unsigned char *)data;
    if (actual) *actual = size;

    // A command header is the command byte and its complement.
    if (size == 2 && bytes[1] == (unsigned char)(bytes[0] ^ XOR)) {
        if (bytes[0] == CMD_VERSION && io->answer_version) {
            unsigned char stray[64];
            assert(io->stray_before_version <= sizeof(stray));
            memset(stray, 0x00, sizeof(stray));
            // An IR cable echoes the command it sends.
            stray[0] = bytes[0];
            if (io->stray_before_version > 1) stray[1] = bytes[1];
            enqueue(io, stray, io->stray_before_version);

            unsigned char reply[VERSION_SIZE + 2];
            memset(reply, 0, sizeof(reply));
            reply[0] = ACK;
            memcpy(reply + 1 + 0x46, "Smart", 5);
            reply[VERSION_SIZE + 1] = END;
            enqueue(io, reply, sizeof(reply));
        } else if (bytes[0] == CMD_READ) {
            io->saw_read_command = 1;
        }
    }
    return LIBDC_STATUS_SUCCESS;
}

static int fake_read(void *userdata, void *data, size_t size,
                     size_t *actual) {
    fake_io_t *io = (fake_io_t *)userdata;
    unsigned char *out = (unsigned char *)data;
    io->reads++;
    if (actual) *actual = 0;
    if (io->reads > READ_BUDGET) {
        return LIBDC_STATUS_IO;
    }

    size_t available = io->queue_len - io->queue_pos;
    if (available > 0) {
        size_t n = size < available ? size : available;
        memcpy(out, io->queue + io->queue_pos, n);
        io->queue_pos += n;
        if (actual) *actual = n;
        return n == size ? LIBDC_STATUS_SUCCESS : LIBDC_STATUS_TIMEOUT;
    }

    if (!io->noise_when_empty) {
        return LIBDC_STATUS_IO;
    }
    io->noise_reads++;
    if (io->cancel_after_noise != 0 &&
        io->noise_reads == io->cancel_after_noise) {
        libdc_download_cancel(io->session);
    }
    memset(out, 0x00, size);
    if (actual) *actual = size;
    return LIBDC_STATUS_SUCCESS;
}

static int fake_purge(void *userdata, unsigned int direction) {
    fake_io_t *io = (fake_io_t *)userdata;
    (void)direction;
    io->queue_len = 0;
    io->queue_pos = 0;
    return LIBDC_STATUS_SUCCESS;
}

// The driver sleeps a second before each retry; the test does not.
static int fake_sleep(void *userdata, unsigned int milliseconds) {
    (void)userdata; (void)milliseconds;
    return LIBDC_STATUS_SUCCESS;
}

static int fake_close(void *userdata) { (void)userdata; return 0; }

static void on_dive(const libdc_parsed_dive_t *dive, void *userdata) {
    (void)dive; (void)userdata;
}

static int run(fake_io_t *io, char *error, size_t error_size) {
    memset(&g_logs, 0, sizeof(g_logs));
    libdc_set_log_callback(count_log, NULL);

    libdc_io_callbacks_t cbs;
    memset(&cbs, 0, sizeof(cbs));
    cbs.read = fake_read;
    cbs.write = fake_write;
    cbs.purge = fake_purge;
    cbs.sleep = fake_sleep;
    cbs.close = fake_close;
    cbs.userdata = io;
    libdc_download_callbacks_t dl;
    memset(&dl, 0, sizeof(dl));
    dl.on_dive = on_dive;

    libdc_download_session_t *session = libdc_download_session_new();
    assert(session != NULL);
    io->session = session;
    unsigned int serial = 0, firmware = 0;
    libdc_clock_sync_status_t clock = LIBDC_CLOCK_SYNC_NOT_REQUESTED;
    int rc = libdc_download_run(session, "Mares", "Smart", 0x10,
                                LIBDC_TRANSPORT_SERIAL, &cbs, NULL, 0, 0, &dl,
                                &serial, &firmware, &clock, error, error_size);
    libdc_download_session_free(session);
    libdc_set_log_callback(NULL, NULL);
    return rc;
}

// Noise from the first byte: the version handshake inside the device open,
// where no cancel hook is installed yet, so only the byte cap can end it.
static void test_noise_during_open_gives_up(void) {
    fake_io_t io;
    memset(&io, 0, sizeof(io));
    io.noise_when_empty = 1;
    char error[256] = {0};
    int rc = run(&io, error, sizeof(error));

    assert(rc != 0);
    assert(io.reads <= (size_t)ATTEMPTS * (MAX_STRAY_BYTES + 1));
    // The run reports the open failure; the reason is in the log. One
    // warning per attempt, not one per byte.
    assert(g_logs.header_warnings == ATTEMPTS);
    assert(g_logs.gave_up_lines == ATTEMPTS);
    printf("PASS: test_noise_during_open_gives_up (%zu reads)\n", io.reads);
}

// Noise once the download is under way: a cancel ends the wait at the next
// byte instead of after the cap.
static void test_cancel_ends_the_wait(void) {
    fake_io_t io;
    memset(&io, 0, sizeof(io));
    io.answer_version = 1;
    io.noise_when_empty = 1;
    io.cancel_after_noise = 100;
    char error[256] = {0};
    int rc = run(&io, error, sizeof(error));

    assert(io.saw_read_command == 1);
    assert(rc == LIBDC_STATUS_CANCELLED);
    assert(io.noise_reads <= io.cancel_after_noise + 1);
    printf("PASS: test_cancel_ends_the_wait\n");
}

// A few bytes ahead of the ACK (the cable's echo of the command, then some
// noise) are still skipped, and the reply is read.
static void test_stray_bytes_before_ack_are_skipped(void) {
    fake_io_t io;
    memset(&io, 0, sizeof(io));
    io.answer_version = 1;
    io.stray_before_version = 5;
    char error[256] = {0};
    int rc = run(&io, error, sizeof(error));

    // The version reply was accepted: the driver went on to read memory,
    // which this fake answers with an I/O error.
    assert(io.saw_read_command == 1);
    assert(rc != 0);
    assert(g_logs.header_warnings == 1);
    assert(g_logs.skipped_lines == 1);
    assert(g_logs.gave_up_lines == 0);
    printf("PASS: test_stray_bytes_before_ack_are_skipped\n");
}

// A reply that starts with the ACK logs nothing about the header.
static void test_clean_reply_logs_no_warning(void) {
    fake_io_t io;
    memset(&io, 0, sizeof(io));
    io.answer_version = 1;
    char error[256] = {0};
    (void)run(&io, error, sizeof(error));

    assert(io.saw_read_command == 1);
    assert(g_logs.header_warnings == 0);
    assert(g_logs.skipped_lines == 0);
    printf("PASS: test_clean_reply_logs_no_warning\n");
}

int main(void) {
    test_noise_during_open_gives_up();
    test_cancel_ends_the_wait();
    test_stray_bytes_before_ack_are_skipped();
    test_clean_reply_logs_no_warning();
    printf("All Mares Icon HD ACK wait tests passed.\n");
    return 0;
}
