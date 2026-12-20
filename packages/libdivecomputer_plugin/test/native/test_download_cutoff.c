// Pins the download cutoff (issue #5820). "Only download dives after a date"
// used to stop the transfer only on Shearwater computers, through their
// timestamp fingerprint; every other computer sent its whole logbook. A
// newest-first download now ends once its dives reach the cutoff, decided by
// the shared helpers tested here.
#include <assert.h>
#include <stdio.h>
#include <string.h>

#include <libdivecomputer/common.h>

#include "libdc_wrapper.h"

static libdc_parsed_dive_t dive_at(int year, int month, int day, int hour,
                                   int minute, int second) {
    libdc_parsed_dive_t dive;
    memset(&dive, 0, sizeof(dive));
    dive.year = year;
    dive.month = month;
    dive.day = day;
    dive.hour = hour;
    dive.minute = minute;
    dive.second = second;
    return dive;
}

// 2026-06-12T14:30:05 as wall-clock seconds.
static const long long kCutoff = 1781274605LL;

static void test_dive_at_the_cutoff_reaches_it(void) {
    libdc_parsed_dive_t dive = dive_at(2026, 6, 12, 14, 30, 5);
    assert(libdc_dive_reaches_cutoff(&dive, kCutoff) == 1);
    printf("  PASS: a dive starting at the cutoff reaches it\n");
}

static void test_dive_before_the_cutoff_reaches_it(void) {
    libdc_parsed_dive_t dive = dive_at(2026, 6, 12, 14, 30, 4);
    assert(libdc_dive_reaches_cutoff(&dive, kCutoff) == 1);
    libdc_parsed_dive_t older = dive_at(1999, 12, 31, 23, 59, 59);
    assert(libdc_dive_reaches_cutoff(&older, kCutoff) == 1);
    printf("  PASS: an older dive reaches the cutoff\n");
}

static void test_dive_after_the_cutoff_does_not(void) {
    libdc_parsed_dive_t dive = dive_at(2026, 6, 12, 14, 30, 6);
    assert(libdc_dive_reaches_cutoff(&dive, kCutoff) == 0);
    printf("  PASS: a newer dive does not reach the cutoff\n");
}

static void test_wall_clock_fields_count_as_utc(void) {
    // A leap day, and the epoch itself, land exactly on their seconds.
    libdc_parsed_dive_t leap = dive_at(2024, 2, 29, 23, 59, 59);
    assert(libdc_dive_reaches_cutoff(&leap, 1709251199LL) == 1);
    assert(libdc_dive_reaches_cutoff(&leap, 1709251198LL) == 0);
    libdc_parsed_dive_t epoch = dive_at(1970, 1, 1, 0, 0, 0);
    assert(libdc_dive_reaches_cutoff(&epoch, 0) == 1);
    assert(libdc_dive_reaches_cutoff(&epoch, -1) == 0);
    // The timezone a computer reports does not move its wall clock.
    libdc_parsed_dive_t zoned = dive_at(2026, 6, 12, 14, 30, 6);
    zoned.timezone = -7200;
    assert(libdc_dive_reaches_cutoff(&zoned, kCutoff) == 0);
    printf("  PASS: wall-clock fields count as UTC\n");
}

static void test_dive_without_a_date_never_reaches_it(void) {
    // A dive with no clock, or a field out of range, says nothing about
    // where the older dives start, so it never ends the download.
    libdc_parsed_dive_t none = dive_at(0, 0, 0, 0, 0, 0);
    assert(libdc_dive_reaches_cutoff(&none, kCutoff) == 0);
    libdc_parsed_dive_t bad_month = dive_at(2020, 13, 1, 0, 0, 0);
    assert(libdc_dive_reaches_cutoff(&bad_month, kCutoff) == 0);
    libdc_parsed_dive_t bad_day = dive_at(2023, 2, 29, 0, 0, 0);
    assert(libdc_dive_reaches_cutoff(&bad_day, kCutoff) == 0);
    libdc_parsed_dive_t bad_hour = dive_at(2020, 1, 1, 24, 0, 0);
    assert(libdc_dive_reaches_cutoff(&bad_hour, kCutoff) == 0);
    libdc_parsed_dive_t bad_minute = dive_at(2020, 1, 1, 0, 60, 0);
    assert(libdc_dive_reaches_cutoff(&bad_minute, kCutoff) == 0);
    libdc_parsed_dive_t bad_second = dive_at(2020, 1, 1, 0, 0, 60);
    assert(libdc_dive_reaches_cutoff(&bad_second, kCutoff) == 0);
    assert(libdc_dive_reaches_cutoff(NULL, kCutoff) == 0);
    printf("  PASS: a dive without a valid date never reaches the cutoff\n");
}

static void test_only_newest_first_families_stop(void) {
    // The fork reverses only the Shearwater Petrel loop (issue #480), so a
    // cutoff there would end the download before the new dives arrive.
    assert(libdc_family_delivers_oldest_first(DC_FAMILY_SHEARWATER_PETREL) == 1);
    assert(libdc_family_delivers_oldest_first(DC_FAMILY_HW_OSTC3) == 0);
    assert(libdc_family_delivers_oldest_first(DC_FAMILY_SHEARWATER_PREDATOR) == 0);
    assert(libdc_family_delivers_oldest_first(DC_FAMILY_SUUNTO_EONSTEEL) == 0);
    printf("  PASS: only newest-first families stop at the cutoff\n");
}

static int run_until_stop(const libdc_parsed_dive_t *dives, int count) {
    int run = 0;
    for (int i = 0; i < count; i++) {
        if (libdc_cutoff_ends_download(&run, &dives[i], kCutoff)) {
            return i;
        }
    }
    return -1;
}

static void test_download_ends_at_the_second_dive_in_a_row(void) {
    // Newest-first: two new dives, then the logbook the diver already has.
    const libdc_parsed_dive_t dives[] = {
        dive_at(2026, 7, 2, 9, 0, 0),
        dive_at(2026, 7, 1, 9, 0, 0),
        dive_at(2026, 6, 12, 14, 30, 5),
        dive_at(2026, 6, 10, 9, 0, 0),
        dive_at(2026, 6, 9, 9, 0, 0),
    };
    // The first dive at the cutoff is still reported; the next one ends it.
    assert(run_until_stop(dives, 5) == 3);
    printf("  PASS: the download ends at the second dive in a row\n");
}

static void test_a_lone_reset_clock_dive_does_not_end_it(void) {
    // A battery change reset the clock: the newest dive reads 2000, and a
    // genuinely new dive is still behind it.
    const libdc_parsed_dive_t dives[] = {
        dive_at(2000, 1, 1, 0, 5, 0),
        dive_at(2026, 7, 1, 9, 0, 0),
        dive_at(2026, 6, 1, 9, 0, 0),
        dive_at(2026, 5, 1, 9, 0, 0),
    };
    assert(run_until_stop(dives, 4) == 3);
    printf("  PASS: a lone reset-clock dive does not end the download\n");
}

static void test_dives_after_the_cutoff_never_end_it(void) {
    const libdc_parsed_dive_t dives[] = {
        dive_at(2026, 8, 1, 9, 0, 0),
        dive_at(0, 0, 0, 0, 0, 0),
        dive_at(2026, 7, 1, 9, 0, 0),
    };
    assert(run_until_stop(dives, 3) == -1);
    assert(libdc_cutoff_ends_download(NULL, &dives[0], kCutoff) == 0);
    printf("  PASS: dives after the cutoff never end the download\n");
}

static void test_session_accepts_a_cutoff(void) {
    libdc_download_session_t *session = libdc_download_session_new();
    assert(session != NULL);
    libdc_download_session_set_cutoff(session, kCutoff);
    libdc_download_session_set_cutoff(NULL, kCutoff);
    libdc_download_session_free(session);
    printf("  PASS: a session takes a cutoff, and a NULL one is ignored\n");
}

int main(void) {
    printf("test_download_cutoff\n");
    test_dive_at_the_cutoff_reaches_it();
    test_dive_before_the_cutoff_reaches_it();
    test_dive_after_the_cutoff_does_not();
    test_wall_clock_fields_count_as_utc();
    test_dive_without_a_date_never_reaches_it();
    test_only_newest_first_families_stop();
    test_download_ends_at_the_second_dive_in_a_row();
    test_a_lone_reset_clock_dive_does_not_end_it();
    test_dives_after_the_cutoff_never_end_it();
    test_session_accepts_a_cutoff();
    printf("All download cutoff tests passed.\n");
    return 0;
}
