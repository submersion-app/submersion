// Pins the download log lines that say where a download resumed and why a
// transferred dive was not delivered (issue #5820). A diver's debug log
// showed an OSTC transferring its whole logbook on one run and three dives on
// the next, but nothing in it named the resume point the run was given, so
// the stale marker behind it could not be told from a missing one.
//
// The formatters are pinned directly; the last tests run the real
// libdc_download_run over a scripted Cressi Goa (the BLE fake from
// test_cressi_goa_ble_download.c) to pin that the run logs its resume point,
// including a fingerprint the computer's driver refuses.
#include <assert.h>
#include <stdio.h>
#include <string.h>

#include <libdivecomputer/common.h>
#include <libdivecomputer/context.h>

#include "libdc_wrapper.h"

static void test_resume_point_names_the_fingerprint(void) {
    // The OSTC fingerprint is the dive's start: year, month, day, hour,
    // minute. This one is 2026-12-01 14:39.
    const unsigned char fingerprint[] = {0x1a, 0x0c, 0x01, 0x0e, 0x27};
    char line[160];
    libdc_describe_resume_point(fingerprint, sizeof(fingerprint),
                                DC_STATUS_SUCCESS, 0, line, sizeof(line));
    assert(strcmp(line, "Fingerprint: resuming after 1a0c010e27") == 0);
    printf("PASS: test_resume_point_names_the_fingerprint\n");
}

static void test_no_fingerprint_says_the_whole_logbook(void) {
    char line[160];
    libdc_describe_resume_point(NULL, 0, DC_STATUS_SUCCESS, 0, line,
                                sizeof(line));
    assert(strcmp(line,
                  "Fingerprint: none, the whole logbook will be "
                  "transferred") == 0);
    const unsigned char fingerprint[] = {0x1a};
    libdc_describe_resume_point(fingerprint, 0, DC_STATUS_SUCCESS, 0, line,
                                sizeof(line));
    assert(strcmp(line,
                  "Fingerprint: none, the whole logbook will be "
                  "transferred") == 0);
    printf("PASS: test_no_fingerprint_says_the_whole_logbook\n");
}

static void test_long_fingerprint_is_cut_to_fit(void) {
    unsigned char fingerprint[64];
    for (unsigned int i = 0; i < sizeof(fingerprint); ++i) {
        fingerprint[i] = (unsigned char)i;
    }
    char line[24];
    libdc_describe_resume_point(fingerprint, sizeof(fingerprint),
                                DC_STATUS_SUCCESS, 0, line, sizeof(line));
    assert(strlen(line) == sizeof(line) - 1);
    assert(strncmp(line, "Fingerprint: resuming", 21) == 0);
    printf("PASS: test_long_fingerprint_is_cut_to_fit\n");
}

static void test_refused_fingerprint_says_the_whole_logbook(void) {
    // hw_ostc3 refuses any fingerprint that is not 5 bytes, and a backend
    // with no set_fingerprint refuses every one: either way the computer
    // sends its whole logbook, and the log must not claim a resume.
    const unsigned char fingerprint[] = {0x1a, 0x0c, 0x01, 0x0e, 0x27, 0x00};
    char line[160];
    libdc_describe_resume_point(fingerprint, sizeof(fingerprint),
                                DC_STATUS_INVALIDARGS, 0, line, sizeof(line));
    assert(strcmp(line,
                  "Fingerprint: 1a0c010e2700 refused by the computer's "
                  "driver (status -2); the whole logbook will be "
                  "transferred") == 0);
    printf("PASS: test_refused_fingerprint_says_the_whole_logbook\n");
}

static void test_a_cutoff_stops_short_of_the_whole_logbook(void) {
    // With a date cutoff the run ends at the cutoff, not after the whole
    // logbook (issue #5820's "only download dives after").
    char line[200];
    libdc_describe_resume_point(NULL, 0, DC_STATUS_SUCCESS, 1, line,
                                sizeof(line));
    assert(strcmp(line,
                  "Fingerprint: none, the download stops at the date "
                  "cutoff") == 0);
    const unsigned char fingerprint[] = {0x1a, 0x0c};
    libdc_describe_resume_point(fingerprint, sizeof(fingerprint),
                                DC_STATUS_INVALIDARGS, 1, line, sizeof(line));
    assert(strcmp(line,
                  "Fingerprint: 1a0c refused by the computer's driver "
                  "(status -2); the download stops at the date cutoff") == 0);
    printf("PASS: test_a_cutoff_stops_short_of_the_whole_logbook\n");
}

static void test_cancelled_dive_is_named(void) {
    char line[160];
    libdc_describe_cancelled_dive(2, line, sizeof(line));
    assert(strcmp(line,
                  "Download cancelled after 2 dives; the dive just "
                  "transferred was not delivered") == 0);
    printf("PASS: test_cancelled_dive_is_named\n");
}

static void test_unparsed_dive_is_named(void) {
    char line[160];
    libdc_describe_unparsed_dive(2, 13245, line, sizeof(line));
    assert(strcmp(line,
                  "A transferred dive (13245 bytes) could not be parsed and "
                  "was skipped; 2 dives delivered before it") == 0);
    printf("PASS: test_unparsed_dive_is_named\n");
}

static void test_null_or_empty_buffer_is_ignored(void) {
    const unsigned char fingerprint[] = {0x1a};
    libdc_describe_resume_point(fingerprint, 1, DC_STATUS_SUCCESS, 0, NULL, 16);
    char line[4] = "abc";
    libdc_describe_resume_point(fingerprint, 1, DC_STATUS_SUCCESS, 0, line, 0);
    libdc_describe_cancelled_dive(1, line, 0);
    libdc_describe_unparsed_dive(1, 1, line, 0);
    assert(strcmp(line, "abc") == 0);
    printf("PASS: test_null_or_empty_buffer_is_ignored\n");
}

// -- A real run over a scripted Cressi Goa ---------------------------------

// Serial 0x00012345, model 4, firmware 300, as test_cressi_goa_ble_download.c
// serves them.
static const unsigned char kVersion03[5] = {0x45, 0x23, 0x01, 0x00, 0x04};
static const unsigned char kVersion04[2] = {0x2C, 0x01};
static const unsigned char kVersion05[2] = {0x00, 0x00};

static int fake_ioctl(void *userdata, unsigned int request, void *data,
                      size_t size) {
    (void)userdata;
    char uuid[LIBDC_BLE_UUID_STRING_SIZE];
    size_t value_size = 0;
    if (libdc_ble_characteristic_read_decode(request, data, size, uuid,
                                             &value_size) !=
        LIBDC_BLE_CHAR_READ_OK) {
        return LIBDC_STATUS_UNSUPPORTED;
    }
    const unsigned char *value = NULL;
    size_t len = 0;
    if (strcmp(uuid, "6e400003-b5a3-f393-e0a9-e50e24dc10b8") == 0) {
        value = kVersion03; len = sizeof(kVersion03);
    } else if (strcmp(uuid, "6e400004-b5a3-f393-e0a9-e50e24dc10b8") == 0) {
        value = kVersion04; len = sizeof(kVersion04);
    } else if (strcmp(uuid, "6e400005-b5a3-f393-e0a9-e50e24dc10b8") == 0) {
        value = kVersion05; len = sizeof(kVersion05);
    } else {
        return LIBDC_STATUS_NOACCESS;
    }
    return libdc_ble_characteristic_read_fill(data, size, value, len);
}

static int fake_read(void *userdata, void *data, size_t size,
                     size_t *actual) {
    (void)userdata; (void)data; (void)size;
    if (actual) *actual = 0;
    return LIBDC_STATUS_IO;  // end the run at the logbook command
}

static int fake_write(void *userdata, const void *data, size_t size,
                      size_t *actual) {
    (void)userdata; (void)data;
    if (actual) *actual = size;
    return LIBDC_STATUS_SUCCESS;
}

// The summary lines logged by the time the link was closed.
static char g_lines_before_close[1024];
static char g_summary_lines[1024];

static int fake_close(void *userdata) {
    (void)userdata;
    memcpy(g_lines_before_close, g_summary_lines, sizeof(g_summary_lines));
    return 0;
}

static void on_dive(const libdc_parsed_dive_t *dive, void *userdata) {
    (void)dive; (void)userdata;
}

// Every "Fingerprint:" line the run logged, newline-separated.
// g_summary_lines holds those at the summary level the exported log keeps.
static char g_fingerprint_lines[1024];

static void append(char *buf, size_t size, const char *message) {
    size_t used = strlen(buf);
    snprintf(buf + used, size - used, "%s\n", message);
}

static void capture_log(int level, const char *message, void *userdata) {
    (void)userdata;
    if (message == NULL) return;
    if (level == LIBDC_LOGLEVEL_SUMMARY) {
        append(g_summary_lines, sizeof(g_summary_lines), message);
    }
    if (strncmp(message, "Fingerprint:", 12) == 0) {
        append(g_fingerprint_lines, sizeof(g_fingerprint_lines), message);
    }
}

static void run_session(const char *vendor, const char *product,
                        unsigned int model, const unsigned char *fingerprint,
                        unsigned int size, int has_cutoff) {
    g_fingerprint_lines[0] = '\0';
    g_summary_lines[0] = '\0';
    g_lines_before_close[0] = '\0';
    libdc_set_log_callback(capture_log, NULL);

    libdc_io_callbacks_t cbs;
    memset(&cbs, 0, sizeof(cbs));
    cbs.read = fake_read;
    cbs.write = fake_write;
    cbs.ioctl = fake_ioctl;
    cbs.close = fake_close;
    libdc_download_callbacks_t dl;
    memset(&dl, 0, sizeof(dl));
    dl.on_dive = on_dive;

    libdc_download_session_t *session = libdc_download_session_new();
    assert(session != NULL);
    if (has_cutoff) {
        // 2026-12-01T00:00:00 as wall-clock seconds.
        libdc_download_session_set_cutoff(session, 1796083200LL);
    }
    unsigned int serial = 0;
    unsigned int firmware = 0;
    libdc_clock_sync_status_t clock = LIBDC_CLOCK_SYNC_NOT_REQUESTED;
    char error[256] = {0};
    libdc_download_run(session, vendor, product, model, LIBDC_TRANSPORT_BLE,
                       &cbs, fingerprint, size, 0, &dl, &serial, &firmware,
                       &clock, error, sizeof(error));
    libdc_download_session_free(session);
    libdc_set_log_callback(NULL, NULL);
}

static void run_with_cutoff(const unsigned char *fingerprint,
                            unsigned int size, int has_cutoff) {
    run_session("Cressi", "Cartesio", 1, fingerprint, size, has_cutoff);
}

static void run_computer(const char *vendor, const char *product,
                         unsigned int model) {
    run_session(vendor, product, model, NULL, 0, 0);
}

static void run_with(const unsigned char *fingerprint, unsigned int size) {
    run_with_cutoff(fingerprint, size, 0);
}

static void test_a_run_logs_no_fingerprint(void) {
    run_with(NULL, 0);
    assert(strcmp(g_fingerprint_lines,
                  "Fingerprint: none, the whole logbook will be "
                  "transferred\n") == 0);
    printf("PASS: test_a_run_logs_no_fingerprint\n");
}

// libdivecomputer's own dc_device_set_fingerprint logs "Fingerprint:
// size=N, data=<hex>" before the driver sees the bytes, so a run that sends a
// fingerprint shows that line first, and a run that sends none shows neither.
static void test_a_run_logs_the_fingerprint_it_resumes_after(void) {
    // The Goa's fingerprint is 6 bytes.
    const unsigned char fingerprint[] = {1, 2, 3, 4, 5, 6};
    run_with(fingerprint, sizeof(fingerprint));
    assert(strcmp(g_fingerprint_lines,
                  "Fingerprint: size=6, data=010203040506\n"
                  "Fingerprint: resuming after 010203040506\n") == 0);
    // Only the wrapper's own line is a summary line: libdivecomputer's dump
    // stays at INFO with the per-packet Read and Write dumps.
    const char *expected = "Fingerprint: resuming after 010203040506\n";
    assert(strncmp(g_summary_lines, expected, strlen(expected)) == 0);
    assert(strstr(g_summary_lines, "size=6") == NULL);
    printf("PASS: test_a_run_logs_the_fingerprint_it_resumes_after\n");
}

// Issue #5294: one line at the end of a run says where its time went, in the
// level the exported log keeps.
static void test_a_run_ends_with_its_transfer_line(void) {
    run_with(NULL, 0);
    const char *line = strstr(g_summary_lines, "Transfer: 0 dives in ");
    assert(line != NULL);
    // The one reply the run waited for failed; it did not time out.
    assert(strstr(line, "; 1 reads (0 bytes, 0 timed out) took ") != NULL);
    // Nothing follows it, so there is exactly one.
    assert(strchr(line, '\n') == line + strlen(line) - 1);
    printf("PASS: test_a_run_ends_with_its_transfer_line\n");
}

// A computer that never answers fails while it is being opened, before any
// dive: that run needs the line as much as a slow one.
static void test_a_computer_that_does_not_open_logs_its_transfer(void) {
    run_computer("Mares", "Genius", 0x1C);
    assert(strstr(g_summary_lines, "Transfer: 0 dives in ") != NULL);
    assert(strstr(g_summary_lines, "Fingerprint:") == NULL);
    printf("PASS: test_a_computer_that_does_not_open_logs_its_transfer\n");
}

// Closing talks to some computers: the Oceanic Atom2 driver sends a quit
// command and can retry it. That time belongs in the line, so it comes after
// the close, which is the last thing the run does with the link.
static void test_the_transfer_line_covers_the_close(void) {
    run_with(NULL, 0);
    assert(strstr(g_lines_before_close, "Fingerprint:") != NULL);
    assert(strstr(g_lines_before_close, "Transfer:") == NULL);
    assert(strstr(g_summary_lines, "Transfer:") != NULL);

    // The same for a computer that does not open.
    run_computer("Mares", "Genius", 0x1C);
    assert(strcmp(g_lines_before_close, "") == 0);
    assert(strstr(g_summary_lines, "Transfer:") != NULL);
    printf("PASS: test_the_transfer_line_covers_the_close\n");
}

static void test_a_run_logs_a_refused_fingerprint(void) {
    const unsigned char fingerprint[] = {1, 2, 3, 4, 5};
    run_with(fingerprint, sizeof(fingerprint));
    assert(strcmp(g_fingerprint_lines,
                  "Fingerprint: size=5, data=0102030405\n"
                  "Fingerprint: 0102030405 refused by the computer's driver "
                  "(status -2); the whole logbook will be transferred\n") ==
           0);
    printf("PASS: test_a_run_logs_a_refused_fingerprint\n");
}

static void test_a_run_with_a_cutoff_says_it_stops_there(void) {
    // The Goa delivers newest-first, so a session cutoff ends its run.
    run_with_cutoff(NULL, 0, 1);
    assert(strcmp(g_fingerprint_lines,
                  "Fingerprint: none, the download stops at the date "
                  "cutoff\n") == 0);
    printf("PASS: test_a_run_with_a_cutoff_says_it_stops_there\n");
}

// Issue #5820: Windows, Linux and Android keep only these levels in the
// exported debug log, so the per-packet dumps never flood it.
static void test_exported_levels(void) {
    assert(libdc_log_level_exported(DC_LOGLEVEL_ERROR));
    assert(libdc_log_level_exported(DC_LOGLEVEL_WARNING));
    assert(libdc_log_level_exported(LIBDC_LOGLEVEL_SUMMARY));
    assert(!libdc_log_level_exported(DC_LOGLEVEL_INFO));
    assert(!libdc_log_level_exported(DC_LOGLEVEL_DEBUG));
    assert(!libdc_log_level_exported(DC_LOGLEVEL_NONE));
    assert(!libdc_log_level_exported(DC_LOGLEVEL_ALL));
    printf("PASS: test_exported_levels\n");
}

static void test_level_names(void) {
    assert(strcmp(libdc_log_level_name(DC_LOGLEVEL_ERROR), "ERROR") == 0);
    assert(strcmp(libdc_log_level_name(DC_LOGLEVEL_WARNING), "WARN") == 0);
    assert(strcmp(libdc_log_level_name(DC_LOGLEVEL_INFO), "INFO") == 0);
    assert(strcmp(libdc_log_level_name(LIBDC_LOGLEVEL_SUMMARY), "INFO") == 0);
    assert(strcmp(libdc_log_level_name(DC_LOGLEVEL_DEBUG), "DEBUG") == 0);
    assert(strcmp(libdc_log_level_name(DC_LOGLEVEL_ALL), "DEBUG") == 0);
    printf("PASS: test_level_names\n");
}

int main(void) {
    test_resume_point_names_the_fingerprint();
    test_no_fingerprint_says_the_whole_logbook();
    test_long_fingerprint_is_cut_to_fit();
    test_refused_fingerprint_says_the_whole_logbook();
    test_a_cutoff_stops_short_of_the_whole_logbook();
    test_cancelled_dive_is_named();
    test_unparsed_dive_is_named();
    test_null_or_empty_buffer_is_ignored();
    test_exported_levels();
    test_level_names();
    test_a_run_logs_no_fingerprint();
    test_a_run_logs_the_fingerprint_it_resumes_after();
    test_a_run_logs_a_refused_fingerprint();
    test_a_run_with_a_cutoff_says_it_stops_there();
    test_a_run_ends_with_its_transfer_line();
    test_a_computer_that_does_not_open_logs_its_transfer();
    test_the_transfer_line_covers_the_close();
    printf("All download log line tests passed.\n");
    return 0;
}
