/* Issue #1801: the McLean Extreme reports CCR dives but upstream tags no gas
   mix, so the app took its diluent for the bottom bailout. Each sample's flag
   byte says whether the diver was on the loop (bit 0x80) and which of the
   eight programmed gases was breathed (bits 2 to 4). The fork tags a gas
   DC_USAGE_DILUENT when any sample breathed it on the loop. This test pins:
   - a gas breathed on the loop is the diluent, an open-circuit gas is not;
   - a diluent later breathed open circuit stays the diluent;
   - an open-circuit dive tags nothing;
   - the app's wrapper (libdc_parse_raw_dive) carries the tag.

   No McLean raw dive is committed, so the record is built here: a 0x5E-byte
   header (gas table at 0x01, atmospheric at 0x1E, density index at 0x23,
   dive mode at 0x2C, sample count at 0x5C) and 4-byte samples. */

#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <libdivecomputer/context.h>
#include <libdivecomputer/descriptor.h>
#include <libdivecomputer/iterator.h>
#include <libdivecomputer/parser.h>

#include "libdc_wrapper.h"

#define SZ_HEADER 0x5E
#define SZ_SAMPLE 4
#define MAX_SAMPLES 16
#define MAX_LOG (SZ_HEADER + MAX_SAMPLES * SZ_SAMPLE)

#define MODE_REC 0
#define MODE_CCR 2
#define LOOP 0x80

typedef struct {
    unsigned int gas_id; /* programmed gas slot, 0 to 7 */
    unsigned int loop;   /* LOOP when on the loop, else 0 */
} mclean_sample_t;

/* Slot 0 is a 10/50 diluent, slot 1 an 18/45 bailout. */
static size_t build_log(unsigned char *log, unsigned int mode, const mclean_sample_t *samples,
                        unsigned int nsamples) {
    memset(log, 0, MAX_LOG);
    log[0x01 + 0] = 10;
    log[0x02 + 0] = 50;
    log[0x01 + 2] = 18;
    log[0x02 + 2] = 45;
    log[0x1E] = 1013 & 0xFF;
    log[0x1F] = (1013 >> 8) & 0xFF;
    log[0x23] = 2; /* salt water */
    log[0x2C] = (unsigned char)mode;
    log[0x5C] = nsamples & 0xFF;
    log[0x5D] = (nsamples >> 8) & 0xFF;
    size_t n = SZ_HEADER;
    for (unsigned int i = 0; i < nsamples; i++) {
        unsigned int depth_dm = 300;
        log[n + 0] = depth_dm & 0xFF;
        log[n + 1] = (depth_dm >> 8) & 0xFF;
        log[n + 2] = 20; /* temperature */
        log[n + 3] = (unsigned char)(samples[i].loop | ((samples[i].gas_id << 2) & 0x1C));
        n += SZ_SAMPLE;
    }
    return n;
}

static dc_descriptor_t *find_extreme(void) {
    dc_iterator_t *iter = NULL;
    if (dc_descriptor_iterator(&iter) != DC_STATUS_SUCCESS || iter == NULL) return NULL;
    dc_descriptor_t *desc = NULL;
    dc_descriptor_t *match = NULL;
    while (dc_iterator_next(iter, &desc) == DC_STATUS_SUCCESS) {
        if (match == NULL && strcmp(dc_descriptor_get_vendor(desc), "McLean") == 0 &&
            strcmp(dc_descriptor_get_product(desc), "Extreme") == 0) {
            match = desc;
            continue;
        }
        dc_descriptor_free(desc);
    }
    dc_iterator_free(iter);
    return match;
}

/* Fills [usage] with each reported gas mix's usage; returns the mix count. */
static unsigned int gas_usages(const unsigned char *log, size_t size, dc_usage_t *usage,
                               double *o2) {
    dc_context_t *context = NULL;
    assert(dc_context_new(&context) == DC_STATUS_SUCCESS);
    dc_descriptor_t *descriptor = find_extreme();
    assert(descriptor != NULL);
    dc_parser_t *parser = NULL;
    assert(dc_parser_new2(&parser, context, descriptor, log, size) == DC_STATUS_SUCCESS);
    unsigned int count = 0;
    assert(dc_parser_get_field(parser, DC_FIELD_GASMIX_COUNT, 0, &count) == DC_STATUS_SUCCESS);
    for (unsigned int i = 0; i < count; i++) {
        dc_gasmix_t gasmix = {0};
        assert(dc_parser_get_field(parser, DC_FIELD_GASMIX, i, &gasmix) == DC_STATUS_SUCCESS);
        usage[i] = gasmix.usage;
        o2[i] = gasmix.oxygen;
    }
    dc_parser_destroy(parser);
    dc_descriptor_free(descriptor);
    dc_context_free(context);
    return count;
}

static void test_loop_gas_is_diluent(void) {
    const mclean_sample_t samples[] = {{0, LOOP}, {0, LOOP}, {0, LOOP}, {1, 0}, {1, 0}};
    unsigned char log[MAX_LOG];
    size_t size = build_log(log, MODE_CCR, samples, 5);

    dc_usage_t usage[8];
    double o2[8];
    unsigned int count = gas_usages(log, size, usage, o2);

    assert(count == 2);
    assert(o2[0] > 0.099 && o2[0] < 0.101);
    assert(usage[0] == DC_USAGE_DILUENT);
    assert(o2[1] > 0.179 && o2[1] < 0.181);
    assert(usage[1] == DC_USAGE_NONE);
    printf("  PASS: loop gas is diluent, open-circuit gas is not\n");
}

static void test_diluent_breathed_open_circuit_later_stays_diluent(void) {
    const mclean_sample_t samples[] = {{0, LOOP}, {0, LOOP}, {0, 0}, {0, 0}};
    unsigned char log[MAX_LOG];
    size_t size = build_log(log, MODE_CCR, samples, 4);

    dc_usage_t usage[8];
    double o2[8];
    unsigned int count = gas_usages(log, size, usage, o2);

    assert(count == 1);
    assert(usage[0] == DC_USAGE_DILUENT);
    printf("  PASS: diluent breathed open circuit later stays diluent\n");
}

static void test_oc_dive_tags_nothing(void) {
    const mclean_sample_t samples[] = {{0, 0}, {0, 0}, {1, 0}};
    unsigned char log[MAX_LOG];
    size_t size = build_log(log, MODE_REC, samples, 3);

    dc_usage_t usage[8];
    double o2[8];
    unsigned int count = gas_usages(log, size, usage, o2);

    assert(count == 2);
    assert(usage[0] == DC_USAGE_NONE);
    assert(usage[1] == DC_USAGE_NONE);
    printf("  PASS: open-circuit dive tags nothing\n");
}

static void test_gas_index_past_the_list_is_rejected(void) {
    const mclean_sample_t samples[] = {{0, LOOP}, {1, 0}};
    unsigned char log[MAX_LOG];
    size_t size = build_log(log, MODE_CCR, samples, 2);

    dc_context_t *context = NULL;
    assert(dc_context_new(&context) == DC_STATUS_SUCCESS);
    dc_descriptor_t *descriptor = find_extreme();
    assert(descriptor != NULL);
    dc_parser_t *parser = NULL;
    assert(dc_parser_new2(&parser, context, descriptor, log, size) == DC_STATUS_SUCCESS);
    dc_gasmix_t gasmix = {0};
    assert(dc_parser_get_field(parser, DC_FIELD_GASMIX, 2, &gasmix) == DC_STATUS_INVALIDARGS);
    assert(dc_parser_get_field(parser, DC_FIELD_GASMIX, 8, &gasmix) == DC_STATUS_INVALIDARGS);
    dc_parser_destroy(parser);
    dc_descriptor_free(descriptor);
    dc_context_free(context);
    printf("  PASS: a gas index past the list is rejected\n");
}

static void test_wrapper_carries_the_diluent_tag(void) {
    const mclean_sample_t samples[] = {{0, LOOP}, {0, LOOP}, {1, 0}};
    unsigned char log[MAX_LOG];
    size_t size = build_log(log, MODE_CCR, samples, 3);

    libdc_parsed_dive_t dive;
    char err[256] = {0};
    int rc = libdc_parse_raw_dive("McLean", "Extreme", 0, log, (unsigned int)size, &dive, err,
                                  sizeof(err));
    if (rc != 0) printf("FAIL: libdc_parse_raw_dive returned %d (%s)\n", rc, err);
    assert(rc == 0);
    assert(dive.gasmix_count == 2);
    assert(dive.gasmixes[0].usage == DC_USAGE_DILUENT);
    assert(dive.gasmixes[1].usage == DC_USAGE_NONE);
    /* libdc_parse_raw_dive fills a caller-owned struct: free its arrays. */
    free(dive.samples);
    free(dive.events);
    printf("  PASS: wrapper carries the diluent tag\n");
}

int main(void) {
    printf("test_mclean_extreme_diluent_usage\n");
    test_loop_gas_is_diluent();
    test_diluent_breathed_open_circuit_later_stays_diluent();
    test_oc_dive_tags_nothing();
    test_gas_index_past_the_list_is_rejected();
    test_wrapper_carries_the_diluent_tag();
    printf("All McLean Extreme diluent usage tests passed.\n");
    return 0;
}
