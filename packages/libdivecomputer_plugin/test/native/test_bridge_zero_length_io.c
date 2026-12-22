// Issue #5879: the iostream bridge completes a zero-length read or write
// itself and never hands it to the platform callback, because the Darwin
// callbacks force-unwrap their buffer and drivers may pass NULL for an empty
// transfer (the Mares set-time reply). No libdivecomputer driver writes zero
// bytes, so the write side cannot be reached through a driver scenario; this
// test calls the static bridge functions directly.
#include <assert.h>
#include <stdio.h>
#include <string.h>

#include "libdc_download.c"  // for the static bridge_read and bridge_write

typedef struct {
    int reads;
    int writes;
} calls_t;

static int counting_read(void *userdata, void *data, size_t size,
                         size_t *actual) {
    calls_t *calls = (calls_t *)userdata;
    calls->reads++;
    assert(data != NULL);
    memset(data, 0x5A, size);
    if (actual) *actual = size;
    return LIBDC_STATUS_SUCCESS;
}

static int counting_write(void *userdata, const void *data, size_t size,
                          size_t *actual) {
    calls_t *calls = (calls_t *)userdata;
    calls->writes++;
    assert(data != NULL);
    if (actual) *actual = size;
    return LIBDC_STATUS_SUCCESS;
}

static libdc_io_callbacks_t make_callbacks(calls_t *calls) {
    libdc_io_callbacks_t cbs;
    memset(&cbs, 0, sizeof(cbs));
    cbs.read = counting_read;
    cbs.write = counting_write;
    cbs.userdata = calls;
    return cbs;
}

static void test_zero_length_read_skips_the_callback(void) {
    calls_t calls = {0, 0};
    libdc_io_callbacks_t cbs = make_callbacks(&calls);

    size_t actual = 99;
    assert(bridge_read(&cbs, NULL, 0, &actual) == DC_STATUS_SUCCESS);
    assert(actual == 0);
    // The caller may also leave out the byte count.
    assert(bridge_read(&cbs, NULL, 0, NULL) == DC_STATUS_SUCCESS);
    assert(calls.reads == 0);
    printf("PASS: test_zero_length_read_skips_the_callback\n");
}

static void test_zero_length_write_skips_the_callback(void) {
    calls_t calls = {0, 0};
    libdc_io_callbacks_t cbs = make_callbacks(&calls);

    size_t actual = 99;
    assert(bridge_write(&cbs, NULL, 0, &actual) == DC_STATUS_SUCCESS);
    assert(actual == 0);
    assert(bridge_write(&cbs, NULL, 0, NULL) == DC_STATUS_SUCCESS);
    assert(calls.writes == 0);
    printf("PASS: test_zero_length_write_skips_the_callback\n");
}

// A real transfer still reaches the callback with the caller's buffer.
static void test_non_empty_transfers_reach_the_callback(void) {
    calls_t calls = {0, 0};
    libdc_io_callbacks_t cbs = make_callbacks(&calls);

    unsigned char buffer[4] = {0};
    size_t actual = 0;
    assert(bridge_read(&cbs, buffer, sizeof(buffer), &actual) ==
           DC_STATUS_SUCCESS);
    assert(actual == sizeof(buffer));
    assert(buffer[0] == 0x5A && buffer[3] == 0x5A);

    actual = 0;
    assert(bridge_write(&cbs, buffer, sizeof(buffer), &actual) ==
           DC_STATUS_SUCCESS);
    assert(actual == sizeof(buffer));
    assert(calls.reads == 1);
    assert(calls.writes == 1);
    printf("PASS: test_non_empty_transfers_reach_the_callback\n");
}

// A transport without a read or write callback still reports it as
// unsupported, empty transfer or not.
static void test_missing_callbacks_stay_unsupported(void) {
    libdc_io_callbacks_t cbs;
    memset(&cbs, 0, sizeof(cbs));
    size_t actual = 0;
    assert(bridge_read(&cbs, NULL, 0, &actual) == DC_STATUS_UNSUPPORTED);
    assert(bridge_write(&cbs, NULL, 0, &actual) == DC_STATUS_UNSUPPORTED);
    printf("PASS: test_missing_callbacks_stay_unsupported\n");
}

int main(void) {
    test_zero_length_read_skips_the_callback();
    test_zero_length_write_skips_the_callback();
    test_non_empty_transfers_reach_the_callback();
    test_missing_callbacks_stay_unsupported();
    printf("All bridge zero-length I/O tests passed.\n");
    return 0;
}
