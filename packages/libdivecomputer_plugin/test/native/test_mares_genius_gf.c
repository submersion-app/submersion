/* Issue #5294: the Mares Genius never reported its gradient factors, so a
   downloaded dive came in with no GF at all, whatever the diver had set.

   The Genius dive header (object type 1, log format 0) holds several
   gradient factor pairs, each a 16-bit little-endian word with GF low in
   bits 0-6 and GF high in bits 7-13:
   - 0x14: the Main GF the diver chose, before any adjustment;
   - 0x18: the Alternate GF for an emergency, 85/85 by default;
   - 0x1C: the GF as the dive ended, repeated in the dive end record. After
     surfacing the Genius lowers the GF for a repetitive dive, so this is
     not what the dive ran on;
   - 0xC0: the GF as the dive began, repeated in the dive start record. This
     is the Main GF with the diver's adjustments and what is left of the
     repetitive one. Only headers from version 1.0 are long enough for it.

   The parser reports the 0xC0 pair. On the reporter's dives it is the one
   that reproduces the no-stop times the computer logged: a Buhlmann
   ZH-L16C run from the tissue record of each of 28 dives lands 1.9 minutes
   from them on average, against 6.2 for 0x14 and 10.5 for 0x1C.

   GENIUS_DIVE is the first 552 bytes of the reporter's dive 27, copied byte
   for byte: the 200-byte header, the profile header, then the DSTR, TISS,
   four DPRS and one AIRS record, each with its own checksum. Its pairs all
   differ: Main 60/80, 58/78 at the start, 52/72 at the end. Only the Genius
   is decoded; the other models that share the header (Sirius, Quad Ci,
   Puck 4 and the rest) keep reporting no GF until a dive from one confirms
   the same offsets.

   Everything goes through the app's wrapper (libdc_parse_raw_dive), the
   path download and re-parse share. */

#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <libdivecomputer/context.h>
#include <libdivecomputer/descriptor.h>
#include <libdivecomputer/iterator.h>
#include <libdivecomputer/parser.h>

#include "libdc_wrapper.h"

#define MARES_VENDOR   "Mares"
#define GENIUS_PRODUCT "Genius"
#define GENIUS_MODEL   0x1C
#define SIRIUS_PRODUCT "Sirius"
#define SIRIUS_MODEL   0x2F

/* The dive mode is the low four bits of the settings. */
#define OFFSET_SETTINGS 0x0C
#define MODE_GAUGE      4
#define MODE_FREEDIVE   5

#define OFFSET_MAIN_GF      0x14
#define OFFSET_ALTERNATE_GF 0x18
#define OFFSET_END_GF       0x1C
#define OFFSET_START_GF     0xC0

/* A version 1.x header ends with 16 bytes that version 0.x does not have. */
#define OFFSET_VERSION_MAJOR 0x03
#define SIZE_HEADER_V0       0xB8
#define SIZE_HEADER_V1       0xC8

/* The profile that follows the header carries its own version. */
#define OFFSET_PROFILE_MINOR (SIZE_HEADER_V1 + 2)
#define OFFSET_PROFILE_MAJOR (SIZE_HEADER_V1 + 3)

static const unsigned char GENIUS_DIVE[] = {
    0x01, 0x00, 0x01, 0x01, 0x1b, 0x00, 0x00, 0x00, 0xcd, 0x65, 0xa9, 0x7e,
    0xa0, 0x62, 0x00, 0x08, 0x00, 0x02, 0x00, 0xc0, 0x3c, 0x28, 0x40, 0x00,
    0xd5, 0x2a, 0x00, 0x08, 0x34, 0x24, 0x00, 0x80, 0xe6, 0x02, 0xd5, 0x00,
    0x74, 0x00, 0x14, 0x01, 0x0e, 0x01, 0x02, 0x20, 0xa4, 0x15, 0x00, 0x00,
    0x00, 0x00, 0x4d, 0x00, 0x01, 0x24, 0x00, 0x00, 0xe9, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x0c, 0x04, 0x31, 0x33, 0x00, 0x00, 0xbc, 0x00, 0x55, 0x02,
    0xad, 0x03, 0x00, 0x00, 0x06, 0x20, 0x02, 0x00, 0xff, 0x00, 0x00, 0x00,
    0x95, 0x27, 0xc0, 0x00, 0xe4, 0x4d, 0x4a, 0x1a, 0x0f, 0x00, 0xc8, 0x00,
    0x64, 0x00, 0x32, 0x00, 0x78, 0x05, 0x00, 0x00, 0x32, 0x19, 0x00, 0x08,
    0x00, 0x00, 0xa0, 0x8c, 0x0b, 0x00, 0xc8, 0x00, 0x64, 0x00, 0x32, 0x00,
    0x40, 0x06, 0x00, 0x00, 0x95, 0x27, 0x00, 0xc0, 0x00, 0x00, 0xa0, 0x8c,
    0x0c, 0x00, 0xc8, 0x00, 0x64, 0x00, 0x32, 0x00, 0x78, 0x05, 0x00, 0x00,
    0x95, 0x27, 0x00, 0x44, 0x00, 0x00, 0xa0, 0x8c, 0x0c, 0x00, 0xc8, 0x00,
    0x64, 0x00, 0x32, 0x00, 0x78, 0x05, 0x00, 0x00, 0x95, 0x27, 0x00, 0x3f,
    0x00, 0x00, 0xa0, 0x8c, 0x0c, 0x00, 0xc8, 0x00, 0x64, 0x00, 0x32, 0x00,
    0x78, 0x05, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x8e, 0x65, 0xa9, 0x7e,
    0x3a, 0x67, 0x24, 0x00, 0xd5, 0x2a, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01,
    0x44, 0x53, 0x54, 0x52, 0xff, 0xff, 0xff, 0xff, 0x1b, 0x00, 0x00, 0x00,
    0xcd, 0x65, 0xa9, 0x7e, 0xa0, 0x62, 0x00, 0x08, 0x3c, 0x28, 0x40, 0x00,
    0xd5, 0x2a, 0x00, 0x08, 0x3a, 0x67, 0x24, 0x00, 0xd5, 0x2a, 0x00, 0x00,
    0xa4, 0x15, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x0c, 0x04,
    0x33, 0x00, 0x00, 0xc0, 0x0f, 0x75, 0x44, 0x53, 0x54, 0x52, 0x54, 0x49,
    0x53, 0x53, 0xe7, 0x77, 0x3d, 0x44, 0x00, 0x00, 0x00, 0x00, 0x29, 0x2c,
    0x3d, 0x44, 0x00, 0x00, 0x00, 0x00, 0x26, 0xdf, 0x3d, 0x44, 0x00, 0x00,
    0x00, 0x00, 0x7d, 0x6b, 0x41, 0x44, 0x00, 0x00, 0x00, 0x00, 0x0e, 0x63,
    0x49, 0x44, 0x00, 0x00, 0x00, 0x00, 0xba, 0x70, 0x53, 0x44, 0x00, 0x00,
    0x00, 0x00, 0xfb, 0x56, 0x5c, 0x44, 0x00, 0x00, 0x00, 0x00, 0xc0, 0xf3,
    0x60, 0x44, 0x00, 0x00, 0x00, 0x00, 0xdc, 0x86, 0x60, 0x44, 0x00, 0x00,
    0x00, 0x00, 0xac, 0x2a, 0x5d, 0x44, 0x00, 0x00, 0x00, 0x00, 0xa1, 0x0c,
    0x59, 0x44, 0x00, 0x00, 0x00, 0x00, 0xfd, 0x79, 0x54, 0x44, 0x00, 0x00,
    0x00, 0x00, 0x24, 0xe7, 0x4f, 0x44, 0x00, 0x00, 0x00, 0x00, 0x06, 0x91,
    0x4b, 0x44, 0x00, 0x00, 0x00, 0x00, 0x72, 0xb0, 0x47, 0x44, 0x00, 0x00,
    0x00, 0x00, 0x82, 0x58, 0x44, 0x44, 0x00, 0x00, 0x00, 0x00, 0xdd, 0x7a,
    0x54, 0x49, 0x53, 0x53, 0x44, 0x50, 0x52, 0x53, 0x26, 0x00, 0x93, 0x05,
    0x0f, 0x01, 0x00, 0x00, 0x00, 0x00, 0x63, 0x00, 0x00, 0x20, 0x00, 0x00,
    0x86, 0xff, 0x86, 0xff, 0x00, 0x00, 0x00, 0x08, 0x11, 0x11, 0x44, 0x50,
    0x52, 0x53, 0x44, 0x50, 0x52, 0x53, 0x28, 0x00, 0xa2, 0x05, 0x0f, 0x01,
    0xfc, 0xff, 0x00, 0x00, 0x63, 0x00, 0x00, 0x20, 0x00, 0x00, 0x1a, 0xff,
    0x88, 0xff, 0x00, 0x00, 0x00, 0x08, 0xe9, 0xa5, 0x44, 0x50, 0x52, 0x53,
    0x44, 0x50, 0x52, 0x53, 0x2b, 0x00, 0xc6, 0x05, 0x10, 0x01, 0xfa, 0xff,
    0x00, 0x00, 0x63, 0x00, 0x00, 0x20, 0x00, 0x00, 0x05, 0xff, 0x8a, 0xff,
    0x00, 0x00, 0x00, 0x08, 0x7b, 0xd5, 0x44, 0x50, 0x52, 0x53, 0x44, 0x50,
    0x52, 0x53, 0x2d, 0x00, 0xd5, 0x05, 0x10, 0x01, 0x03, 0x00, 0x00, 0x00,
    0x63, 0x00, 0x00, 0x20, 0x00, 0x00, 0x05, 0xff, 0x8c, 0xff, 0x00, 0x00,
    0x00, 0x08, 0xf1, 0xa4, 0x44, 0x50, 0x52, 0x53, 0x41, 0x49, 0x52, 0x53,
    0x34, 0x4e, 0xfe, 0x00, 0xcc, 0x00, 0xc3, 0x99, 0x41, 0x49, 0x52, 0x53,
};

static void put_gf(unsigned char *data, unsigned int offset,
                   unsigned int low, unsigned int high) {
    unsigned int word = (low & 0x7F) | ((high & 0x7F) << 7);
    data[offset + 0] = (unsigned char)(word & 0xFF);
    data[offset + 1] = (unsigned char)((word >> 8) & 0xFF);
}

/* libdc_parse_raw_dive fills a caller-owned struct, so its two heap members
   are released individually. */
static void release(libdc_parsed_dive_t *dive) {
    free(dive->samples);
    free(dive->events);
    dive->samples = NULL;
    dive->events = NULL;
}

static void parse(const char *product, unsigned int model,
                  const unsigned char *data, unsigned int size,
                  libdc_parsed_dive_t *dive) {
    char err[256] = {0};
    memset(dive, 0, sizeof(*dive));
    int rc = libdc_parse_raw_dive(MARES_VENDOR, product, model,
                                  data, size, dive, err, sizeof(err));
    if (rc != 0) {
        printf("FAIL: libdc_parse_raw_dive returned %d (%s)\n", rc, err);
    }
    assert(rc == 0);
}

static unsigned char *copy_dive(void) {
    unsigned char *data = (unsigned char *)malloc(sizeof(GENIUS_DIVE));
    assert(data != NULL);
    memcpy(data, GENIUS_DIVE, sizeof(GENIUS_DIVE));
    return data;
}

/* The reporter's dive reports the GF it ran on, not the Main GF or the GF
   lowered after surfacing. */
static void test_reports_gf_at_dive_start(void) {
    libdc_parsed_dive_t dive;
    parse(GENIUS_PRODUCT, GENIUS_MODEL, GENIUS_DIVE, sizeof(GENIUS_DIVE),
          &dive);

    printf("  reporter dive: model %u, GF %u/%u, %u samples\n",
           dive.deco_model_type, dive.gf_low, dive.gf_high,
           dive.sample_count);
    assert(dive.deco_model_type == DC_DECOMODEL_BUHLMANN);
    assert(dive.deco_conservatism == 0);
    assert(dive.gf_low == 58);
    assert(dive.gf_high == 78);
    assert(dive.sample_count == 4);

    release(&dive);
    printf("PASS: test_reports_gf_at_dive_start\n");
}

/* The pair comes from 0xC0 alone, whatever the other pairs hold. The top two
   bits of the word are flags the dives set in every combination, so they must
   not leak into the GF. */
static void test_reads_only_the_start_pair(void) {
    unsigned char *data = copy_dive();
    put_gf(data, OFFSET_MAIN_GF, 30, 85);
    put_gf(data, OFFSET_ALTERNATE_GF, 40, 90);
    put_gf(data, OFFSET_END_GF, 35, 70);
    put_gf(data, OFFSET_START_GF, 25, 77);
    data[OFFSET_START_GF + 1] |= 0xC0;

    libdc_parsed_dive_t dive;
    parse(GENIUS_PRODUCT, GENIUS_MODEL, data, sizeof(GENIUS_DIVE), &dive);

    printf("  edited pairs: GF %u/%u\n", dive.gf_low, dive.gf_high);
    assert(dive.deco_model_type == DC_DECOMODEL_BUHLMANN);
    assert(dive.gf_low == 25);
    assert(dive.gf_high == 77);

    release(&dive);
    free(data);
    printf("PASS: test_reads_only_the_start_pair\n");
}

/* A pair the Genius could never have run on is no reading: a zero, a value
   over 100, or GF low above GF high leaves the GF unknown, and the rest of
   the dive still parses. */
static void test_rejects_an_impossible_pair(void) {
    static const unsigned int pairs[][2] = {
        {0, 72}, {52, 0}, {101, 110}, {52, 127}, {80, 60},
    };
    for (unsigned int i = 0; i < sizeof(pairs) / sizeof(pairs[0]); i++) {
        unsigned char *data = copy_dive();
        put_gf(data, OFFSET_START_GF, pairs[i][0], pairs[i][1]);

        libdc_parsed_dive_t dive;
        parse(GENIUS_PRODUCT, GENIUS_MODEL, data, sizeof(GENIUS_DIVE), &dive);

        printf("  pair %u/%u: model %u, GF %u/%u\n", pairs[i][0],
               pairs[i][1], dive.deco_model_type, dive.gf_low, dive.gf_high);
        assert(dive.deco_model_type == DC_DECOMODEL_NONE);
        assert(dive.gf_low == 0);
        assert(dive.gf_high == 0);
        assert(dive.sample_count == 4);

        release(&dive);
        free(data);
    }
    printf("PASS: test_rejects_an_impossible_pair\n");
}

/* A version 0.x header stops before 0xC0, where the profile already begins,
   so there is no GF to read. */
static void test_older_header_reports_no_gf(void) {
    const unsigned int size =
        sizeof(GENIUS_DIVE) - (SIZE_HEADER_V1 - SIZE_HEADER_V0);
    unsigned char *data = (unsigned char *)malloc(size);
    assert(data != NULL);
    memcpy(data, GENIUS_DIVE, SIZE_HEADER_V0);
    memcpy(data + SIZE_HEADER_V0, GENIUS_DIVE + SIZE_HEADER_V1,
           sizeof(GENIUS_DIVE) - SIZE_HEADER_V1);
    data[OFFSET_VERSION_MAJOR] = 0;

    libdc_parsed_dive_t dive;
    parse(GENIUS_PRODUCT, GENIUS_MODEL, data, size, &dive);

    printf("  version 0.x header: model %u, GF %u/%u\n",
           dive.deco_model_type, dive.gf_low, dive.gf_high);
    assert(dive.deco_model_type == DC_DECOMODEL_NONE);
    assert(dive.gf_low == 0);
    assert(dive.gf_high == 0);
    assert(dive.sample_count == 4);

    release(&dive);
    free(data);
    printf("PASS: test_older_header_reports_no_gf\n");
}

/* The Genius writes the header while it downloads, so a dive from before the
   1.2 firmware also arrives with a version 1.1 header; only its profile keeps
   the old version, 0.2. No such dive has confirmed what 0xC0 holds. */
static void test_older_profile_reports_no_gf(void) {
    unsigned char *data = copy_dive();
    data[OFFSET_PROFILE_MINOR] = 2;
    data[OFFSET_PROFILE_MAJOR] = 0;

    libdc_parsed_dive_t dive;
    parse(GENIUS_PRODUCT, GENIUS_MODEL, data, sizeof(GENIUS_DIVE), &dive);

    printf("  version 0.2 profile: model %u, GF %u/%u\n",
           dive.deco_model_type, dive.gf_low, dive.gf_high);
    assert(dive.deco_model_type == DC_DECOMODEL_NONE);
    assert(dive.gf_low == 0);
    assert(dive.gf_high == 0);
    assert(dive.sample_count == 4);

    release(&dive);
    free(data);
    printf("PASS: test_older_profile_reports_no_gf\n");
}

static dc_descriptor_t *genius_descriptor(void) {
    dc_iterator_t *iterator = NULL;
    assert(dc_descriptor_iterator(&iterator) == DC_STATUS_SUCCESS);
    dc_descriptor_t *descriptor = NULL;
    while (dc_iterator_next(iterator, &descriptor) == DC_STATUS_SUCCESS) {
        if (strcmp(dc_descriptor_get_vendor(descriptor), MARES_VENDOR) == 0 &&
            strcmp(dc_descriptor_get_product(descriptor),
                   GENIUS_PRODUCT) == 0) {
            break;
        }
        dc_descriptor_free(descriptor);
        descriptor = NULL;
    }
    dc_iterator_free(iterator);
    assert(descriptor != NULL);
    return descriptor;
}

/* The app's wrapper skips a field on any error, but other callers of
   libdivecomputer (its own dctool among them) drop the whole dive on anything
   but "unsupported". A GF that is not there must not cost them the dive. */
static void test_missing_gf_answers_unsupported(void) {
    static const unsigned int pairs[][2] = {{0, 0}, {52, 127}};
    dc_context_t *context = NULL;
    assert(dc_context_new(&context) == DC_STATUS_SUCCESS);
    dc_descriptor_t *descriptor = genius_descriptor();

    for (unsigned int i = 0; i < sizeof(pairs) / sizeof(pairs[0]); i++) {
        unsigned char *data = copy_dive();
        put_gf(data, OFFSET_START_GF, pairs[i][0], pairs[i][1]);

        dc_parser_t *parser = NULL;
        assert(dc_parser_new2(&parser, context, descriptor, data,
                              sizeof(GENIUS_DIVE)) == DC_STATUS_SUCCESS);
        dc_decomodel_t decomodel = {DC_DECOMODEL_NONE};
        dc_status_t status =
            dc_parser_get_field(parser, DC_FIELD_DECOMODEL, 0, &decomodel);
        printf("  pair %u/%u: status %d\n", pairs[i][0], pairs[i][1],
               (int)status);
        assert(status == DC_STATUS_UNSUPPORTED);

        dc_parser_destroy(parser);
        free(data);
    }

    dc_descriptor_free(descriptor);
    dc_context_free(context);
    printf("PASS: test_missing_gf_answers_unsupported\n");
}

/* A gauge or freedive runs no deco model, so the GF still in its header is a
   setting the dive did not use. */
static void test_modes_without_deco_report_no_gf(void) {
    static const unsigned char modes[] = {MODE_GAUGE, MODE_FREEDIVE};
    for (unsigned int i = 0; i < sizeof(modes); i++) {
        unsigned char *data = copy_dive();
        data[OFFSET_SETTINGS] =
            (unsigned char)((data[OFFSET_SETTINGS] & 0xF0) | modes[i]);

        libdc_parsed_dive_t dive;
        parse(GENIUS_PRODUCT, GENIUS_MODEL, data, sizeof(GENIUS_DIVE), &dive);

        printf("  mode %u: model %u, GF %u/%u\n", modes[i],
               dive.deco_model_type, dive.gf_low, dive.gf_high);
        assert(dive.deco_model_type == DC_DECOMODEL_NONE);
        assert(dive.gf_low == 0);
        assert(dive.gf_high == 0);
        assert(dive.sample_count == 4);

        release(&dive);
        free(data);
    }
    printf("PASS: test_modes_without_deco_report_no_gf\n");
}

/* The other models that share the Genius header are not decoded yet. */
static void test_other_models_report_no_gf(void) {
    libdc_parsed_dive_t dive;
    parse(SIRIUS_PRODUCT, SIRIUS_MODEL, GENIUS_DIVE, sizeof(GENIUS_DIVE),
          &dive);

    printf("  as a Sirius: model %u, GF %u/%u\n", dive.deco_model_type,
           dive.gf_low, dive.gf_high);
    assert(dive.deco_model_type == DC_DECOMODEL_NONE);
    assert(dive.gf_low == 0);
    assert(dive.gf_high == 0);

    release(&dive);
    printf("PASS: test_other_models_report_no_gf\n");
}

int main(void) {
    printf("=== Mares Genius gradient factor tests ===\n");
    test_reports_gf_at_dive_start();
    test_reads_only_the_start_pair();
    test_rejects_an_impossible_pair();
    test_older_header_reports_no_gf();
    test_older_profile_reports_no_gf();
    test_missing_gf_answers_unsupported();
    test_modes_without_deco_report_no_gf();
    test_other_models_report_no_gf();
    printf("All Mares Genius gradient factor tests passed.\n");
    return 0;
}
