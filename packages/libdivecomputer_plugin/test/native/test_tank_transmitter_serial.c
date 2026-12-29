/* Two dive computers paired to the same air-integration transmitter log the
   same cylinder, whatever gas mix each had programmed for it. The transmitter
   serial is therefore the cylinder's identity across computers, and the
   consolidation code needs it on every downloaded tank.

   libdivecomputer's Shearwater parser already decodes the serial from opening
   record 5 (and 6/7 for tanks 3 and 4) but never exposed it through
   DC_FIELD_TANK. The fork adds `dc_tank_t.serial`; this test pins the value
   the wrapper carries out of it.

   Fixture: the Petrel 3 CCR dive shared with test_multi_transmitter_pressure.
   Its opening record 5 holds the BCD serials 12 30 86 and 10 96 23, decoded
   by hand from the raw bytes, not from the code under test. The Petrel 3 is
   not a Teric, so the Teric digit-pair swap does not apply.

   Teric (issue #5782): upstream reverses the three BCD digit pairs of every
   Teric serial. Teric logs of log version 16 and newer store the serial in
   the same order as every other Shearwater: a transmitter labelled 180777
   holds the bytes 18 07 77, and the reversal turned it into 770718, so a
   Teric and a Perdix 2 on the same transmitter named it differently. The
   reversal now applies only to older Teric logs. The Teric cases below turn
   the Petrel 3 fixture into a Teric in memory: the final record's model byte
   decides the model, and opening record 4 holds the log version. */

#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "libdc_wrapper.h"

#define EXPECTED_TANK0_SERIAL 123086u
#define EXPECTED_TANK1_SERIAL 109623u

/* The fixture's serials with their three digit pairs reversed. */
#define REVERSED_TANK0_SERIAL 863012u
#define REVERSED_TANK1_SERIAL 239610u

/* Byte offsets in the fixture, read off its 32-byte PNF records. */
#define OPENING4_OFFSET 128u
#define LOGVERSION_OFFSET (OPENING4_OFFSET + 16u)
#define FINAL_OFFSET 22272u
#define FINAL_MODEL_OFFSET (FINAL_OFFSET + 13u)
#define MODEL_PETREL3 10u
#define MODEL_TERIC 8u

static unsigned int load_fixture(const char *path, unsigned char **out) {
    *out = NULL;
    FILE *f = fopen(path, "rb");
    if (!f) return 0;
    fseek(f, 0, SEEK_END);
    long len = ftell(f);
    fseek(f, 0, SEEK_SET);
    if (len <= 0) { fclose(f); return 0; }
    unsigned char *buf = (unsigned char *)malloc((size_t)len);
    if (!buf) { fclose(f); return 0; }
    size_t read = fread(buf, 1, (size_t)len, f);
    fclose(f);
    if (read != (size_t)len) { free(buf); return 0; }
    *out = buf;
    return (unsigned int)read;
}

/* Parses the fixture, first rewriting the final record's model byte and
   opening record 4's log version. */
static void parse_fixture_as(libdc_parsed_dive_t *dive, unsigned char model,
                             unsigned char logversion) {
    unsigned char *data = NULL;
    unsigned int size = load_fixture("fixtures/petrel3_ccr_o2_cells.bin", &data);
    assert(size == 22400);
    assert(data != NULL);

    /* Guard the offsets: the fixture must still be what they describe. */
    assert(data[OPENING4_OFFSET] == 0x14);
    assert(data[LOGVERSION_OFFSET] == 17);
    assert(data[FINAL_OFFSET] == 0xFF);
    assert(data[FINAL_MODEL_OFFSET] == MODEL_PETREL3);

    data[FINAL_MODEL_OFFSET] = model;
    data[LOGVERSION_OFFSET] = logversion;

    char err[256] = {0};
    int rc = libdc_parse_raw_dive("Shearwater", "Petrel 3", 10, data, size, dive,
                                  err, sizeof(err));
    if (rc != 0) {
        printf("FAIL: libdc_parse_raw_dive returned %d (%s)\n", rc, err);
    }
    assert(rc == 0);
    free(data);
}

static void parse_fixture(libdc_parsed_dive_t *dive) {
    parse_fixture_as(dive, MODEL_PETREL3, 17);
}

/* libdc_parse_raw_dive fills a caller-owned struct: free its arrays, not it. */
static void free_dive(libdc_parsed_dive_t *dive) {
    free(dive->samples);
    free(dive->events);
}

/* Each active transmitter's serial must ride along with its tank. */
static void test_tanks_carry_transmitter_serials(void) {
    libdc_parsed_dive_t dive;
    parse_fixture(&dive);

    assert(dive.tank_count == 2);
    printf("  tank 0 serial %u, tank 1 serial %u\n",
           dive.tanks[0].serial, dive.tanks[1].serial);
    assert(dive.tanks[0].serial == EXPECTED_TANK0_SERIAL);
    assert(dive.tanks[1].serial == EXPECTED_TANK1_SERIAL);

    free_dive(&dive);
    printf("PASS: test_tanks_carry_transmitter_serials\n");
}

/* Slots beyond tank_count are untouched by the parser and must read as
   "no transmitter", so a binding that walks the whole array cannot invent a
   serial for a tank that does not exist. */
static void test_unused_tank_slots_have_no_serial(void) {
    libdc_parsed_dive_t dive;
    parse_fixture(&dive);

    for (unsigned int t = dive.tank_count; t < LIBDC_MAX_TANKS; t++) {
        assert(dive.tanks[t].serial == 0);
    }

    free_dive(&dive);
    printf("PASS: test_unused_tank_slots_have_no_serial\n");
}

/* A Teric log of log version 16 or newer stores the serial in the order
   printed on the transmitter: it must come out unchanged, the same as a
   Perdix or Petrel paired to that transmitter reports it. */
static void test_current_teric_logs_keep_the_serial_order(void) {
    const unsigned char versions[] = {16, 17};
    for (size_t v = 0; v < sizeof(versions); v++) {
        libdc_parsed_dive_t dive;
        parse_fixture_as(&dive, MODEL_TERIC, versions[v]);

        assert(dive.tank_count == 2);
        printf("  teric log v%u: tank 0 serial %u, tank 1 serial %u\n",
               versions[v], dive.tanks[0].serial, dive.tanks[1].serial);
        assert(dive.tanks[0].serial == EXPECTED_TANK0_SERIAL);
        assert(dive.tanks[1].serial == EXPECTED_TANK1_SERIAL);
        free_dive(&dive);
    }
    printf("PASS: test_current_teric_logs_keep_the_serial_order\n");
}

/* Older Teric logs keep upstream's digit-pair reversal: nothing shows those
   logs store the canonical order, and upstream reversed them on evidence. */
static void test_older_teric_logs_reverse_the_digit_pairs(void) {
    libdc_parsed_dive_t dive;
    parse_fixture_as(&dive, MODEL_TERIC, 15);

    assert(dive.tank_count == 2);
    printf("  teric log v15: tank 0 serial %u, tank 1 serial %u\n",
           dive.tanks[0].serial, dive.tanks[1].serial);
    assert(dive.tanks[0].serial == REVERSED_TANK0_SERIAL);
    assert(dive.tanks[1].serial == REVERSED_TANK1_SERIAL);
    free_dive(&dive);
    printf("PASS: test_older_teric_logs_reverse_the_digit_pairs\n");
}

int main(void) {
    printf("Running tank transmitter serial tests...\n");
    test_tanks_carry_transmitter_serials();
    test_unused_tank_slots_have_no_serial();
    test_current_teric_logs_keep_the_serial_order();
    test_older_teric_logs_reverse_the_digit_pairs();
    printf("All tank transmitter serial tests passed\n");
    return 0;
}
