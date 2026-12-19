/* Issue #5064: the Halcyon Symbios writes one ID_GAS_CONFIG record (type
   0x11, 8 bytes) per programmed gas slot ahead of its first depth record:
   GAS1 to GAS5 in slots 0 to 4, DIL1 to DIL3 in slots 5 to 7. Offset 2 is
   the slot, 3 the O2 percent, 4 the helium percent, 5 a flag set on the
   slots that are turned on. The same record later in the log is a gas
   switch. The parser used to import every slot with a mix, so an OC dive
   on GAS1 came in with eight cylinders.

   The eight records in REPORTER_GAS_LIST are copied byte for byte from the
   reporter's dive 18 (Handset, firmware 2.36.12, binary log version 1.13,
   CSV format 1.03), whose CSV export reads GAS1 28/0 enabled and GAS2 to
   GAS5 disabled. Only the flag at offset 5 tells GAS1 from the others;
   DIL1 carries it too.

   This test pins:
   - an OC dive keeps only the enabled GAS slots (no diluent);
   - a CCR dive also keeps the enabled diluent;
   - a gas switch to a slot left out as disabled brings that gas in and
     switches to it, so a gas the diver breathed is never dropped;
   - a tank transmitter naming a disabled slot does the same, instead of
     failing the whole dive with "Invalid gas mix id";
   - a list with no slot turned on (a firmware that leaves offset 5 at 0)
     lists every slot, as before, rather than none; so does an OC list
     whose only slot turned on is a diluent, a slot written twice is listed
     once, and a transmitter ahead of the first depth record already finds
     the full list, including a slot written after that transmitter, and
     so does a transmitter ahead of every gas config record, whose tank
     gets the gas of the slot it named, even a slot that is off, and so
     does one inside the list that names a slot not written yet;
   - a gas from an ID_GAS_SWITCH record does not stop the fallback;
   - a gas switch after the fallback still switches;
   - a slot first seen after the first depth record, never kept aside, is
     listed without a gas switch, as before.

   The rest of the log is built here: a header record (sample interval at
   offset 10, dive mode at offset 13), the gas list, then depth records.
   Everything goes through the app's wrapper (libdc_parse_raw_dive), the
   path download and re-parse share. */

#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>

#include "libdc_wrapper.h"

#define ID_HEADER 0x01
#define ID_DEPTH 0x03
#define ID_GAS_SWITCH 0x02
#define ID_GAS_TRANSMITTER 0x06
#define ID_GAS_CONFIG 0x11
#define HEADER_SIZE 64
#define MAX_LOG 512

#define MODE_OC 0
#define MODE_CCR 1

static const unsigned char REPORTER_GAS_LIST[] = {
    0x11, 0x08, 0x00, 0x1c, 0x00, 0x01, 0x00, 0x00, /* GAS1 28/0 on  */
    0x11, 0x08, 0x01, 0x20, 0x00, 0x00, 0x00, 0x00, /* GAS2 32/0 off */
    0x11, 0x08, 0x02, 0x15, 0x00, 0x00, 0x00, 0x00, /* GAS3 21/0 off */
    0x11, 0x08, 0x03, 0x15, 0x00, 0x00, 0x00, 0x00, /* GAS4 21/0 off */
    0x11, 0x08, 0x04, 0x15, 0x00, 0x00, 0x00, 0x00, /* GAS5 21/0 off */
    0x11, 0x08, 0x05, 0x15, 0x00, 0x01, 0x00, 0x00, /* DIL1 21/0 on  */
    0x11, 0x08, 0x06, 0x15, 0x00, 0x00, 0x00, 0x00, /* DIL2 21/0 off */
    0x11, 0x08, 0x07, 0x15, 0x00, 0x00, 0x00, 0x00, /* DIL3 21/0 off */
};

typedef struct {
    unsigned char data[MAX_LOG];
    size_t size;
} log_t;

static void put(log_t *log, const unsigned char *bytes, size_t n) {
    assert(log->size + n <= MAX_LOG);
    memcpy(log->data + log->size, bytes, n);
    log->size += n;
}

static void put_header(log_t *log, unsigned char mode) {
    unsigned char header[HEADER_SIZE] = {0};
    header[0] = ID_HEADER;
    header[1] = HEADER_SIZE;
    header[2] = 7;   /* model: Symbios Handset */
    header[10] = 5;  /* sample interval, seconds */
    header[13] = mode;
    put(log, header, sizeof(header));
}

static void put_depth(log_t *log, unsigned int depth_cm) {
    const unsigned char record[] = {ID_DEPTH, 4, depth_cm & 0xFF, (depth_cm >> 8) & 0xFF};
    put(log, record, sizeof(record));
}

static void put_gas(log_t *log, unsigned char slot, unsigned char o2, unsigned char he,
                    unsigned char flag) {
    const unsigned char record[] = {ID_GAS_CONFIG, 8, slot, o2, he, flag, 0, 0};
    put(log, record, sizeof(record));
}

/* The reporter's transmitter record, with [slot] as the gas it names:
   180 bar (0x0708 tenths), transmitter 0x045c. */
static void put_transmitter(log_t *log, unsigned char slot) {
    const unsigned char record[] = {ID_GAS_TRANSMITTER, 12, slot, 0, 0x78, 0x0b,
                                    0x08, 0x07, 0x5c, 0x04, 0, 0};
    put(log, record, sizeof(record));
}

/* A transmitter record with its own [id], so it makes a tank of its own. */
static void put_transmitter_id(log_t *log, unsigned char slot, unsigned int id) {
    const unsigned char record[] = {ID_GAS_TRANSMITTER, 12, slot, 0, 0x78, 0x0b,
                                    0x08, 0x07, id & 0xFF, (id >> 8) & 0xFF, 0, 0};
    put(log, record, sizeof(record));
}

static void parse(const log_t *log, libdc_parsed_dive_t *dive) {
    char err[256] = {0};
    int rc = libdc_parse_raw_dive("Halcyon", "Symbios Handset", 7, log->data,
                                  (unsigned int)log->size, dive, err, sizeof(err));
    if (rc != 0) printf("FAIL: libdc_parse_raw_dive returned %d (%s)\n", rc, err);
    assert(rc == 0);
}

/* libdc_parse_raw_dive fills a caller-owned struct: free its arrays. */
static void release(libdc_parsed_dive_t *dive) {
    free(dive->samples);
    free(dive->events);
}

static int near(double a, double b) { return fabs(a - b) < 1e-9; }

static void test_oc_dive_keeps_only_the_enabled_gas(void) {
    log_t log = {{0}, 0};
    put_header(&log, MODE_OC);
    put(&log, REPORTER_GAS_LIST, sizeof(REPORTER_GAS_LIST));
    put_depth(&log, 130);
    put_gas(&log, 0, 0x1c, 0, 1); /* the dive starts on GAS1 */
    put_depth(&log, 800);
    put_depth(&log, 1100);

    libdc_parsed_dive_t dive;
    parse(&log, &dive);

    assert(dive.gasmix_count == 1);
    assert(near(dive.gasmixes[0].oxygen, 0.28));
    assert(near(dive.gasmixes[0].helium, 0.0));
    assert(dive.sample_count == 3);
    assert(dive.samples[2].gasmix == 0);
    release(&dive);
    printf("  PASS: OC dive keeps only the enabled gas\n");
}

static void test_ccr_dive_keeps_the_enabled_diluent(void) {
    log_t log = {{0}, 0};
    put_header(&log, MODE_CCR);
    put(&log, REPORTER_GAS_LIST, sizeof(REPORTER_GAS_LIST));
    put_depth(&log, 130);
    put_depth(&log, 800);

    libdc_parsed_dive_t dive;
    parse(&log, &dive);

    assert(dive.gasmix_count == 2);
    assert(near(dive.gasmixes[0].oxygen, 0.28));
    assert(near(dive.gasmixes[1].oxygen, 0.21));
    release(&dive);
    printf("  PASS: CCR dive keeps the enabled diluent\n");
}

static void test_switch_to_a_disabled_gas_brings_it_in(void) {
    log_t log = {{0}, 0};
    put_header(&log, MODE_OC);
    put_gas(&log, 0, 0x1c, 0, 1); /* GAS1 28/0 on  */
    put_gas(&log, 1, 0x32, 0, 0); /* GAS2 50/0 off */
    put_depth(&log, 2000);
    put_gas(&log, 0, 0x1c, 0, 1); /* start on GAS1 */
    put_depth(&log, 2100);
    put_depth(&log, 600);
    put_gas(&log, 1, 0x32, 0, 1); /* switch to GAS2 */
    put_depth(&log, 590);

    libdc_parsed_dive_t dive;
    parse(&log, &dive);

    assert(dive.gasmix_count == 2);
    assert(near(dive.gasmixes[0].oxygen, 0.28));
    assert(near(dive.gasmixes[1].oxygen, 0.50));
    assert(dive.sample_count == 4);
    assert(dive.samples[1].gasmix == 0);
    assert(dive.samples[3].gasmix == 1);
    release(&dive);
    printf("  PASS: a switch to a disabled gas brings it in\n");
}

static void test_transmitter_on_a_disabled_gas_brings_it_in(void) {
    log_t log = {{0}, 0};
    put_header(&log, MODE_OC);
    put_gas(&log, 0, 0x1c, 0, 1); /* GAS1 28/0 on  */
    put_gas(&log, 1, 0x32, 0, 0); /* GAS2 50/0 off */
    put_depth(&log, 2000);
    put_transmitter(&log, 0);
    put_depth(&log, 600);
    put_transmitter(&log, 1);
    put_depth(&log, 590);

    libdc_parsed_dive_t dive;
    parse(&log, &dive);

    assert(dive.gasmix_count == 2);
    assert(near(dive.gasmixes[1].oxygen, 0.50));
    assert(dive.sample_count == 3);
    assert(dive.samples[0].gasmix == 0);
    assert(dive.samples[2].gasmix == 1);
    release(&dive);
    printf("  PASS: a transmitter on a disabled gas brings it in\n");
}

static void test_no_slot_turned_on_lists_every_slot(void) {
    log_t log = {{0}, 0};
    put_header(&log, MODE_OC);
    put_gas(&log, 0, 0x1c, 0, 0); /* GAS1 28/0, flag 0 */
    put_gas(&log, 1, 0x32, 0, 0); /* GAS2 50/0, flag 0 */
    put_depth(&log, 2000);
    put_transmitter(&log, 1);
    put_depth(&log, 1900);

    libdc_parsed_dive_t dive;
    parse(&log, &dive);

    assert(dive.gasmix_count == 2);
    assert(near(dive.gasmixes[0].oxygen, 0.28));
    assert(near(dive.gasmixes[1].oxygen, 0.50));
    assert(dive.samples[0].gasmix == 1);
    release(&dive);
    printf("  PASS: no slot turned on lists every slot\n");
}

static void test_oc_list_with_only_a_diluent_on_lists_every_slot(void) {
    log_t log = {{0}, 0};
    put_header(&log, MODE_OC);
    put_gas(&log, 0, 0x1c, 0, 0); /* GAS1 28/0 off */
    put_gas(&log, 5, 0x15, 0, 1); /* DIL1 21/0 on  */
    put_depth(&log, 2000);
    put_depth(&log, 1900);

    libdc_parsed_dive_t dive;
    parse(&log, &dive);

    assert(dive.gasmix_count == 2);
    assert(near(dive.gasmixes[0].oxygen, 0.28));
    assert(near(dive.gasmixes[1].oxygen, 0.21));
    release(&dive);
    printf("  PASS: OC list with only a diluent on lists every slot\n");
}

static void test_repeated_off_slot_is_listed_once(void) {
    log_t log = {{0}, 0};
    put_header(&log, MODE_OC);
    put_gas(&log, 0, 0x1c, 0, 0); /* GAS1 28/0, flag 0 */
    put_gas(&log, 0, 0x1c, 0, 0); /* the same slot again */
    put_gas(&log, 1, 0x32, 0, 0); /* GAS2 50/0, flag 0 */
    put_depth(&log, 2000);

    libdc_parsed_dive_t dive;
    parse(&log, &dive);

    assert(dive.gasmix_count == 2);
    assert(near(dive.gasmixes[0].oxygen, 0.28));
    assert(near(dive.gasmixes[1].oxygen, 0.50));
    release(&dive);
    printf("  PASS: a repeated off slot is listed once\n");
}

static void test_transmitter_before_depth_finds_the_fallback_list(void) {
    log_t log = {{0}, 0};
    put_header(&log, MODE_OC);
    put_gas(&log, 0, 0x1c, 0, 0); /* GAS1 28/0, flag 0 */
    put_gas(&log, 1, 0x32, 0, 0); /* GAS2 50/0, flag 0 */
    put_transmitter(&log, 1);
    put_depth(&log, 2000);
    put_depth(&log, 1900);

    libdc_parsed_dive_t dive;
    parse(&log, &dive);

    assert(dive.gasmix_count == 2);
    assert(dive.samples[0].gasmix == 1);
    assert(dive.tank_count == 1);
    assert(dive.tanks[0].gasmix == 1);
    release(&dive);
    printf("  PASS: a transmitter before depth finds the fallback list\n");
}

static void test_slot_after_the_fallback_is_listed(void) {
    log_t log = {{0}, 0};
    put_header(&log, MODE_OC);
    put_gas(&log, 0, 0x1c, 0, 0); /* GAS1 28/0, flag 0 */
    put_transmitter(&log, 0);     /* closes the list: every slot */
    put_gas(&log, 1, 0x32, 0, 0); /* GAS2 50/0, flag 0, still before depth */
    put_depth(&log, 2000);

    libdc_parsed_dive_t dive;
    parse(&log, &dive);

    assert(dive.gasmix_count == 2);
    assert(near(dive.gasmixes[0].oxygen, 0.28));
    assert(near(dive.gasmixes[1].oxygen, 0.50));
    release(&dive);
    printf("  PASS: a slot after the fallback is listed\n");
}

static void test_transmitter_before_any_slot_still_falls_back(void) {
    log_t log = {{0}, 0};
    put_header(&log, MODE_OC);
    put_transmitter(&log, 0);     /* ahead of every gas config record */
    put_gas(&log, 0, 0x1c, 0, 0); /* GAS1 28/0, flag 0 */
    put_gas(&log, 1, 0x32, 0, 0); /* GAS2 50/0, flag 0 */
    put_depth(&log, 2000);

    libdc_parsed_dive_t dive;
    parse(&log, &dive);

    assert(dive.gasmix_count == 2);
    assert(near(dive.gasmixes[0].oxygen, 0.28));
    assert(near(dive.gasmixes[1].oxygen, 0.50));
    assert(dive.tank_count == 1);
    assert(dive.tanks[0].gasmix == 0); /* the slot the transmitter named */
    release(&dive);
    printf("  PASS: a transmitter before any slot still falls back\n");
}

static void test_early_transmitter_on_an_off_slot_brings_it_in(void) {
    log_t log = {{0}, 0};
    put_header(&log, MODE_OC);
    put_transmitter(&log, 1);     /* ahead of every gas config record */
    put_gas(&log, 0, 0x1c, 0, 1); /* GAS1 28/0 on  */
    put_gas(&log, 1, 0x32, 0, 0); /* GAS2 50/0 off */
    put_depth(&log, 2000);

    libdc_parsed_dive_t dive;
    parse(&log, &dive);

    assert(dive.gasmix_count == 2);
    assert(near(dive.gasmixes[1].oxygen, 0.50));
    assert(dive.tank_count == 1);
    assert(dive.tanks[0].gasmix == 1);
    release(&dive);
    printf("  PASS: an early transmitter on an off slot brings it in\n");
}

static void test_transmitter_inside_the_list_waits_for_its_slot(void) {
    log_t log = {{0}, 0};
    put_header(&log, MODE_OC);
    put_gas(&log, 0, 0x1c, 0, 1); /* GAS1 28/0 on  */
    put_transmitter(&log, 1);     /* names GAS2 before its record */
    put_gas(&log, 1, 0x32, 0, 0); /* GAS2 50/0 off */
    put_depth(&log, 2000);

    libdc_parsed_dive_t dive;
    parse(&log, &dive);

    assert(dive.gasmix_count == 2);
    assert(near(dive.gasmixes[1].oxygen, 0.50));
    assert(dive.tank_count == 1);
    assert(dive.tanks[0].gasmix == 1);
    release(&dive);
    printf("  PASS: a transmitter inside the list waits for its slot\n");
}

static void test_second_transmitter_waits_after_a_resolved_one(void) {
    log_t log = {{0}, 0};
    put_header(&log, MODE_OC);
    put_gas(&log, 0, 0x1c, 0, 1);        /* GAS1 28/0 on  */
    put_transmitter_id(&log, 0, 0x045c); /* resolves GAS1 */
    put_transmitter_id(&log, 1, 0x0777); /* names GAS2 before its record */
    put_gas(&log, 1, 0x32, 0, 1);        /* GAS2 50/0 on  */
    put_transmitter_id(&log, 0, 0x045c); /* GAS1 again */
    put_depth(&log, 2000);

    libdc_parsed_dive_t dive;
    parse(&log, &dive);

    assert(dive.gasmix_count == 2);
    assert(near(dive.gasmixes[1].oxygen, 0.50));
    assert(dive.tank_count == 2);
    assert(dive.tanks[0].gasmix == 0);
    assert(dive.tanks[1].gasmix == 1);
    release(&dive);
    printf("  PASS: a second transmitter waits for its slot after a resolved one\n");
}

static void test_gas_switch_record_does_not_stop_the_fallback(void) {
    log_t log = {{0}, 0};
    put_header(&log, MODE_OC);
    const unsigned char gas_switch[] = {ID_GAS_SWITCH, 4, 0x15, 0x00}; /* 21/0 */
    put(&log, gas_switch, sizeof(gas_switch));
    put_gas(&log, 0, 0x1c, 0, 0); /* GAS1 28/0, flag 0 */
    put_gas(&log, 1, 0x32, 0, 0); /* GAS2 50/0, flag 0 */
    put_depth(&log, 2000);

    libdc_parsed_dive_t dive;
    parse(&log, &dive);

    assert(dive.gasmix_count == 3);
    assert(near(dive.gasmixes[0].oxygen, 0.21));
    assert(near(dive.gasmixes[1].oxygen, 0.28));
    assert(near(dive.gasmixes[2].oxygen, 0.50));
    release(&dive);
    printf("  PASS: a gas switch record does not stop the fallback\n");
}

static void test_switch_after_the_fallback_switches(void) {
    log_t log = {{0}, 0};
    put_header(&log, MODE_OC);
    put_gas(&log, 0, 0x1c, 0, 0); /* GAS1 28/0, flag 0 */
    put_gas(&log, 1, 0x32, 0, 0); /* GAS2 50/0, flag 0 */
    put_depth(&log, 2000);
    put_gas(&log, 0, 0x1c, 0, 1); /* start on GAS1 */
    put_depth(&log, 600);
    put_gas(&log, 1, 0x32, 0, 1); /* switch to GAS2 */
    put_depth(&log, 590);

    libdc_parsed_dive_t dive;
    parse(&log, &dive);

    assert(dive.gasmix_count == 2);
    assert(dive.sample_count == 3);
    assert(dive.samples[0].gasmix == 0); /* the start switch */
    assert(dive.samples[2].gasmix == 1);
    release(&dive);
    printf("  PASS: a switch after the fallback switches\n");
}

static void test_slot_first_seen_after_depth_lists_without_a_switch(void) {
    log_t log = {{0}, 0};
    put_header(&log, MODE_OC);
    put_depth(&log, 500);
    put_gas(&log, 0, 0x1c, 0, 1); /* GAS1 28/0 on, after the first depth */
    put_gas(&log, 1, 0x32, 0, 1); /* GAS2 50/0 on */
    put_depth(&log, 600);

    libdc_parsed_dive_t dive;
    parse(&log, &dive);

    assert(dive.gasmix_count == 2);
    assert(dive.sample_count == 2);
    assert(dive.samples[0].gasmix == UINT32_MAX);
    assert(dive.samples[1].gasmix == UINT32_MAX);
    release(&dive);
    printf("  PASS: a slot first seen after depth lists without a switch\n");
}

int main(void) {
    printf("test_halcyon_symbios_gas_config\n");
    test_oc_dive_keeps_only_the_enabled_gas();
    test_ccr_dive_keeps_the_enabled_diluent();
    test_switch_to_a_disabled_gas_brings_it_in();
    test_transmitter_on_a_disabled_gas_brings_it_in();
    test_no_slot_turned_on_lists_every_slot();
    test_oc_list_with_only_a_diluent_on_lists_every_slot();
    test_repeated_off_slot_is_listed_once();
    test_transmitter_before_depth_finds_the_fallback_list();
    test_slot_after_the_fallback_is_listed();
    test_transmitter_before_any_slot_still_falls_back();
    test_early_transmitter_on_an_off_slot_brings_it_in();
    test_transmitter_inside_the_list_waits_for_its_slot();
    test_second_transmitter_waits_after_a_resolved_one();
    test_gas_switch_record_does_not_stop_the_fallback();
    test_switch_after_the_fallback_switches();
    test_slot_first_seen_after_depth_lists_without_a_switch();
    return 0;
}
