// Issue #5879: a Mares Smart over USB on macOS took the whole app down once
// the download had finished and the clock sync ran. The Mares set-time
// command has no reply payload, so the driver reads zero bytes into a NULL
// buffer. The bridge handed that NULL straight to the platform read callback,
// and the Darwin serial, FTDI and USB HID callbacks force-unwrap their buffer
// (`data!`), which traps.
//
// This test drives the real mares_iconhd.c through the wrapper over a
// scripted serial iostream. The fake read refuses a NULL buffer the way the
// Swift callbacks do, so the clock sync fails here exactly where it crashed
// on the device.
#include <assert.h>
#include <stdio.h>
#include <string.h>

#include "libdc_wrapper.h"

#define ACK 0xAA
#define END 0xEA
#define XOR 0xA5
#define CMD_VERSION 0xC2
#define CMD_READ 0xE7
#define CMD_SET_TIME 0xB0
#define VERSION_SIZE 140

// Payload sizes the driver writes after the ACK: address and length for a
// memory read, a 32-bit timestamp for the set-time command.
#define READ_PAYLOAD 8
#define SET_TIME_PAYLOAD 4

typedef struct {
    unsigned char queue[1024];
    size_t queue_len;
    size_t queue_pos;
    // The command whose payload is due next; 0 = none.
    unsigned char pending;
    int set_time_payloads;
    int null_buffer_reads;
    int null_buffer_writes;
} fake_io_t;

static void enqueue(fake_io_t *io, const unsigned char *data, size_t size) {
    assert(io->queue_len + size <= sizeof(io->queue));
    memcpy(io->queue + io->queue_len, data, size);
    io->queue_len += size;
}

static void enqueue_byte(fake_io_t *io, unsigned char byte) {
    enqueue(io, &byte, 1);
}

static int fake_write(void *userdata, const void *data, size_t size,
                      size_t *actual) {
    fake_io_t *io = (fake_io_t *)userdata;
    if (actual) *actual = 0;
    // Mirrors `data!` in the Darwin write callbacks.
    if (data == NULL) {
        io->null_buffer_writes++;
        return LIBDC_STATUS_IO;
    }
    const unsigned char *bytes = (const unsigned char *)data;
    if (actual) *actual = size;

    // A command header is the command byte and its complement.
    if (size == 2 && bytes[1] == (unsigned char)(bytes[0] ^ XOR)) {
        switch (bytes[0]) {
        case CMD_VERSION: {
            unsigned char reply[VERSION_SIZE + 2];
            memset(reply, 0, sizeof(reply));
            reply[0] = ACK;
            memcpy(reply + 1 + 0x46, "Smart", 5);
            reply[VERSION_SIZE + 1] = END;
            enqueue(io, reply, sizeof(reply));
            break;
        }
        case CMD_READ:
        case CMD_SET_TIME:
            enqueue_byte(io, ACK);
            io->pending = bytes[0];
            break;
        default:
            break;
        }
        return LIBDC_STATUS_SUCCESS;
    }

    if (io->pending == CMD_READ && size == READ_PAYLOAD) {
        // Erased memory: every serial byte and both logbook pointers read
        // back as 0xFF, which the driver takes as an empty logbook.
        unsigned int length = (unsigned int)bytes[4] |
                              ((unsigned int)bytes[5] << 8) |
                              ((unsigned int)bytes[6] << 16) |
                              ((unsigned int)bytes[7] << 24);
        assert(length + 1 <= sizeof(io->queue) - io->queue_len);
        for (unsigned int i = 0; i < length; i++) enqueue_byte(io, 0xFF);
        enqueue_byte(io, END);
        io->pending = 0;
    } else if (io->pending == CMD_SET_TIME && size == SET_TIME_PAYLOAD) {
        // No reply payload: the trailer follows the ACK directly.
        io->set_time_payloads++;
        enqueue_byte(io, END);
        io->pending = 0;
    }
    return LIBDC_STATUS_SUCCESS;
}

static int fake_read(void *userdata, void *data, size_t size,
                     size_t *actual) {
    fake_io_t *io = (fake_io_t *)userdata;
    if (actual) *actual = 0;
    // Mirrors `data!` in the Darwin read callbacks, which trap on NULL.
    if (data == NULL) {
        io->null_buffer_reads++;
        return LIBDC_STATUS_IO;
    }

    size_t available = io->queue_len - io->queue_pos;
    size_t n = size < available ? size : available;
    memcpy(data, io->queue + io->queue_pos, n);
    io->queue_pos += n;
    if (actual) *actual = n;
    if (io->queue_pos == io->queue_len) {
        io->queue_len = 0;
        io->queue_pos = 0;
    }
    return n == size ? LIBDC_STATUS_SUCCESS : LIBDC_STATUS_TIMEOUT;
}

static int fake_purge(void *userdata, unsigned int direction) {
    fake_io_t *io = (fake_io_t *)userdata;
    (void)direction;
    io->queue_len = 0;
    io->queue_pos = 0;
    return LIBDC_STATUS_SUCCESS;
}

static int fake_sleep(void *userdata, unsigned int milliseconds) {
    (void)userdata; (void)milliseconds;
    return LIBDC_STATUS_SUCCESS;
}

static int fake_close(void *userdata) { (void)userdata; return 0; }

static void on_dive(const libdc_parsed_dive_t *dive, void *userdata) {
    (void)dive; (void)userdata;
}

static int run(fake_io_t *io, int sync_clock,
               libdc_clock_sync_status_t *clock) {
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
    unsigned int serial = 0, firmware = 0;
    char error[256] = {0};
    int rc = libdc_download_run(session, "Mares", "Smart", 0x10,
                                LIBDC_TRANSPORT_SERIAL, &cbs, NULL, 0,
                                sync_clock, &dl, &serial, &firmware, clock,
                                error, sizeof(error));
    libdc_download_session_free(session);
    return rc;
}

// The crash on the device: after a clean download, setting the clock reads
// the set-time reply, which has no payload.
static void test_clock_sync_never_hands_a_null_buffer_to_the_transport(void) {
    fake_io_t io;
    memset(&io, 0, sizeof(io));
    libdc_clock_sync_status_t clock = LIBDC_CLOCK_SYNC_NOT_REQUESTED;
    int rc = run(&io, 1, &clock);

    assert(rc == 0);
    assert(io.set_time_payloads == 1);
    assert(io.null_buffer_reads == 0);
    assert(io.null_buffer_writes == 0);
    assert(clock == LIBDC_CLOCK_SYNC_SYNCED);
    printf("PASS: test_clock_sync_never_hands_a_null_buffer_to_the_transport\n");
}

// The same download without a clock sync, as a control: it already worked.
static void test_download_without_clock_sync_succeeds(void) {
    fake_io_t io;
    memset(&io, 0, sizeof(io));
    libdc_clock_sync_status_t clock = LIBDC_CLOCK_SYNC_SYNCED;
    int rc = run(&io, 0, &clock);

    assert(rc == 0);
    assert(io.set_time_payloads == 0);
    assert(io.null_buffer_reads == 0);
    assert(clock == LIBDC_CLOCK_SYNC_NOT_REQUESTED);
    printf("PASS: test_download_without_clock_sync_succeeds\n");
}

int main(void) {
    test_download_without_clock_sync_succeeds();
    test_clock_sync_never_hands_a_null_buffer_to_the_transport();
    printf("All Mares Icon HD clock sync tests passed.\n");
    return 0;
}
