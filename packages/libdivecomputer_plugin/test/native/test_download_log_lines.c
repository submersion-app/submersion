// Pins the download log lines that say where a download resumed and why a
// transferred dive was not delivered (issue #5820). A diver's debug log
// showed an OSTC transferring its whole logbook on one run and three dives on
// the next, but nothing in it named the resume point the run was given, so
// the stale marker behind it could not be told from a missing one.
#include <assert.h>
#include <stdio.h>
#include <string.h>

#include "libdc_wrapper.h"

static void test_resume_point_names_the_fingerprint(void) {
    // The OSTC fingerprint is the dive's start: year, month, day, hour,
    // minute. This one is 2026-12-01 14:39.
    const unsigned char fingerprint[] = {0x1a, 0x0c, 0x01, 0x0e, 0x27};
    char line[160];
    libdc_describe_resume_point(fingerprint, sizeof(fingerprint), line,
                                sizeof(line));
    assert(strcmp(line, "Fingerprint: resuming after 1a0c010e27") == 0);
    printf("PASS: test_resume_point_names_the_fingerprint\n");
}

static void test_no_fingerprint_says_the_whole_logbook(void) {
    char line[160];
    libdc_describe_resume_point(NULL, 0, line, sizeof(line));
    assert(strcmp(line,
                  "Fingerprint: none, the whole logbook will be "
                  "transferred") == 0);
    const unsigned char fingerprint[] = {0x1a};
    libdc_describe_resume_point(fingerprint, 0, line, sizeof(line));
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
    libdc_describe_resume_point(fingerprint, sizeof(fingerprint), line,
                                sizeof(line));
    assert(strlen(line) == sizeof(line) - 1);
    assert(strncmp(line, "Fingerprint: resuming", 21) == 0);
    printf("PASS: test_long_fingerprint_is_cut_to_fit\n");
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
    libdc_describe_resume_point(fingerprint, 1, NULL, 16);
    char line[4] = "abc";
    libdc_describe_resume_point(fingerprint, 1, line, 0);
    libdc_describe_cancelled_dive(1, line, 0);
    libdc_describe_unparsed_dive(1, 1, line, 0);
    assert(strcmp(line, "abc") == 0);
    printf("PASS: test_null_or_empty_buffer_is_ignored\n");
}

int main(void) {
    test_resume_point_names_the_fingerprint();
    test_no_fingerprint_says_the_whole_logbook();
    test_long_fingerprint_is_cut_to_fit();
    test_cancelled_dive_is_named();
    test_unparsed_dive_is_named();
    test_null_or_empty_buffer_is_ignored();
    printf("All download log line tests passed.\n");
    return 0;
}
