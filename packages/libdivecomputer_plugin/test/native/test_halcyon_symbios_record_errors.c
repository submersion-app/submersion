/* Issue #6429: a Halcyon Symbios dive of 80 minutes with one Tank Pod came
   in with a profile that stopped at 36 minutes, a duration of 0, a maximum
   depth of 0, the import time as its start, and no tank pressure at all.
   Every download stopped at the same point.

   The parser works out the summary (clock, duration, maximum depth, tanks)
   while it walks the records, and it used to give up on the whole walk at
   the first record it did not accept. The samples before that record had
   already been reported, so they were all that was left: no clock, no
   duration, and no tank for the pressure readings to belong to.

   No log from that dive is at hand, so which record stopped it is not known.
   This test puts each record that could do it at 36 minutes into an 80 minute
   dive and pins that it costs no more than itself:
   - a gas the diver edits during the dive (the same slot, another mix) is a
     new gas and a switch to it, as upstream reads it, and editing it back
     finds the first gas again. A tank seen before the edit keeps the mix it
     was dived with, also one seen ahead of the gas list. An edit ahead of the
     first depth record is no switch, and the list has room for eight slots
     and several edits. On the loop, an edited diluent and its first mix are
     both reported as diluents, so the app reads no bailout to open circuit;
   - a tank transmitter naming a slot the gas list does not hold keeps its
     pressure readings, and does not undo a gas switch;
   - a record type of an unexpected size is passed over, with one warning,
     since its own length says where the next one starts.

   A log whose records cannot be followed any further (a zero length, a length
   past the end, or a record type that changes size within the log, which
   means a damaged length) still fails, so a re-parse never replaces a stored
   profile with part of one. But the summary of what was read is reported,
   which a download keeps. A size mismatch in a record the clock depends on
   (header, log version, depth) fails the same way, since passing it over
   would shift every later sample. */

#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>

#include <libdivecomputer/context.h>
#include <libdivecomputer/descriptor.h>
#include <libdivecomputer/iterator.h>
#include <libdivecomputer/parser.h>

#include "libdc_wrapper.h"

#define ID_HEADER 0x01
#define ID_DEPTH 0x03
#define ID_GAS_TRANSMITTER 0x06
#define ID_GPS 0x08
#define ID_TANK_TRANSMITTER 0x12
#define ID_FOOTER 0x0C
#define ID_LOG_VERSION 0x0F
#define ID_TRIM 0x10
#define ID_GAS_CONFIG 0x11
#define ID_SGC 0x14
#define ID_GF_DATA 0x15
#define ID_UNKNOWN 0x20 /* no such type: a newer firmware's record */

#define MAX_LOG 65536
#define INTERVAL 5
#define NSAMPLES (80 * 60 / INTERVAL)
#define NBEFORE (36 * 60 / INTERVAL)

/* Seconds since 2021-01-01: 2026-12-28 12:00:00 UTC. */
#define TIME_START 189000000u

#define MODE_OC 0
#define MODE_CCR 1

#define HEADER_MODE (4 + 13) /* the dive mode, behind the log version record */

typedef struct {
    unsigned char data[MAX_LOG];
    size_t size;
} log_t;

static void put(log_t *log, const unsigned char *bytes, size_t n) {
    assert(log->size + n <= MAX_LOG);
    memcpy(log->data + log->size, bytes, n);
    log->size += n;
}

static void set_uint32_le(unsigned char *out, unsigned int value) {
    for (unsigned int i = 0; i < 4; i++) out[i] = (value >> (8 * i)) & 0xFF;
}

static void put_gas(log_t *log, unsigned char slot, unsigned char o2, unsigned char flag) {
    const unsigned char record[] = {ID_GAS_CONFIG, 8, slot, o2, 0, flag, 0, 0};
    put(log, record, sizeof(record));
}

static void put_transmitter_id(log_t *log, unsigned char slot, unsigned int pressure,
                               unsigned int id) {
    const unsigned char record[] = {ID_GAS_TRANSMITTER, 12, slot, 0, 0x78, 0x0b,
                                    pressure & 0xFF, (pressure >> 8) & 0xFF,
                                    id & 0xFF, (id >> 8) & 0xFF, 0, 0};
    put(log, record, sizeof(record));
}

static void put_transmitter(log_t *log, unsigned char slot, unsigned int pressure) {
    put_transmitter_id(log, slot, pressure, 0x045c);
}

static void put_depth(log_t *log) {
    const unsigned char record[] = {ID_DEPTH, 4, 0xD0, 0x07}; /* 20 m */
    put(log, record, sizeof(record));
}

/* A record of [length] bytes, zeros behind the type and the length. */
static void put_zeros(log_t *log, unsigned char type, unsigned char length) {
    unsigned char record[255] = {type, length};
    put(log, record, length);
}

/* Log version 1.13 and a header on UTC+2. */
static void put_header(log_t *log) {
    const unsigned char version[] = {ID_LOG_VERSION, 4, 1, 13};
    unsigned char header[64] = {ID_HEADER, 64};
    log->size = 0;
    header[2] = 7; /* model: Symbios Handset */
    header[10] = INTERVAL;
    header[13] = MODE_OC;
    header[14] = 2; /* hours */
    set_uint32_le(header + 24, TIME_START);
    put(log, version, sizeof(version));
    put(log, header, sizeof(header));
}

/* The header, then GAS1 32/0 on and GAS2 50/0 off. */
static void put_start(log_t *log) {
    put_header(log);
    put_gas(log, 0, 32, 1);
    put_gas(log, 1, 50, 0);
}

/* Samples [from] to [to]: 20 m, 25 m at 60 minutes, one trim reading and one
   Tank Pod reading, 0.1 bar down per sample from 220 bar. */
static void put_samples(log_t *log, unsigned int from, unsigned int to) {
    for (unsigned int i = from; i < to; i++) {
        unsigned int depth = i == 60 * 60 / INTERVAL ? 2500 : 2000;
        const unsigned char record[] = {ID_DEPTH, 4, depth & 0xFF, (depth >> 8) & 0xFF};
        const unsigned char trim[] = {ID_TRIM, 4, (unsigned char)-12, 0};
        put(log, record, sizeof(record));
        put(log, trim, sizeof(trim));
        put_transmitter(log, 0, 2200 - i);
    }
}

static void put_footer(log_t *log) {
    unsigned char footer[16] = {ID_FOOTER, 16};
    set_uint32_le(footer + 8, TIME_START + 80 * 60);
    put(log, footer, sizeof(footer));
}

static int parse(const log_t *log, libdc_parsed_dive_t *dive) {
    char err[256] = {0};
    return libdc_parse_raw_dive("Halcyon", "Symbios Handset", 7, log->data,
                                (unsigned int)log->size, dive, err, sizeof(err));
}

static void release(libdc_parsed_dive_t *dive) {
    free(dive->samples);
    free(dive->events);
}

static int near(double a, double b) { return fabs(a - b) < 1e-6; }

/* The dive as the diver made it: all 80 minutes, its own clock, and the
   pressure from the first sample to the last. */
static void expect_whole_dive(const libdc_parsed_dive_t *dive) {
    assert(dive->sample_count == NSAMPLES);
    assert(dive->duration == 80 * 60);
    assert(near(dive->max_depth, 25.0));
    assert(dive->year == 2026 && dive->month == 12 && dive->day == 28);
    assert(dive->hour == 14 && dive->minute == 0 && dive->second == 0);
    assert(dive->timezone == 2 * 3600);

    assert(dive->tank_count == 1);
    assert(dive->tanks[0].serial == 0x045c);
    assert(near(dive->tanks[0].beginpressure, 220.0));
    assert(near(dive->tanks[0].endpressure, 220.0 - (NSAMPLES - 1) / 10.0));
    for (unsigned int i = 0; i < NSAMPLES; i++) {
        assert(near(dive->samples[i].tank_pressure[0], 220.0 - i / 10.0));
        assert(dive->samples[i].trim == -12);
    }
}

static log_t g_log;

static void test_plain_dive(void) {
    put_start(&g_log);
    put_samples(&g_log, 0, NSAMPLES);
    put_footer(&g_log);

    libdc_parsed_dive_t dive;
    assert(parse(&g_log, &dive) == 0);
    expect_whole_dive(&dive);
    assert(dive.gasmix_count == 1);
    release(&dive);
    printf("  PASS: a plain dive is read whole\n");
}

static void test_gas_edited_during_the_dive(void) {
    put_start(&g_log);
    put_samples(&g_log, 0, NBEFORE);
    put_gas(&g_log, 0, 28, 1); /* GAS1 was 32/0 */
    put_samples(&g_log, NBEFORE, NSAMPLES);
    put_footer(&g_log);

    libdc_parsed_dive_t dive;
    assert(parse(&g_log, &dive) == 0);
    expect_whole_dive(&dive);
    assert(dive.gasmix_count == 2);
    assert(near(dive.gasmixes[0].oxygen, 0.32));
    assert(near(dive.gasmixes[1].oxygen, 0.28));
    assert(dive.samples[NBEFORE - 2].gasmix == 0);
    assert(dive.samples[NBEFORE].gasmix == 1);
    assert(dive.samples[NSAMPLES - 1].gasmix == 1);
    release(&dive);
    printf("  PASS: a gas edited during the dive is a new gas\n");
}

static void test_gas_edited_back_is_the_first_gas(void) {
    put_start(&g_log);
    put_samples(&g_log, 0, NBEFORE);
    /* More edits than the gas list has room for, were each one a new gas. */
    for (unsigned int i = 0; i < 8; i++) {
        put_gas(&g_log, 0, 28, 1);
        put_gas(&g_log, 0, 32, 1);
    }
    put_samples(&g_log, NBEFORE, NSAMPLES);
    put_footer(&g_log);

    libdc_parsed_dive_t dive;
    assert(parse(&g_log, &dive) == 0);
    expect_whole_dive(&dive);
    assert(dive.gasmix_count == 2);
    assert(near(dive.gasmixes[0].oxygen, 0.32));
    assert(dive.samples[NSAMPLES - 1].gasmix == 0);
    release(&dive);
    printf("  PASS: a gas edited back is the first gas again\n");
}

static void test_gas_edited_before_the_dive_is_one_gas(void) {
    put_start(&g_log);
    put_gas(&g_log, 0, 28, 1); /* GAS1 again, still ahead of the first depth */
    put_samples(&g_log, 0, NSAMPLES);
    put_footer(&g_log);

    libdc_parsed_dive_t dive;
    assert(parse(&g_log, &dive) == 0);
    expect_whole_dive(&dive);
    assert(dive.gasmix_count == 1);
    assert(near(dive.gasmixes[0].oxygen, 0.28));
    release(&dive);
    printf("  PASS: a gas edited before the dive is one gas\n");
}

static void test_transmitter_on_an_unlisted_slot_keeps_its_pressure(void) {
    put_start(&g_log);
    put_samples(&g_log, 0, NBEFORE);
    /* The same Tank Pod, now on GAS4, which has no mix and is not listed. It
       overrides the sample's own reading, so it repeats that value. */
    put_transmitter(&g_log, 3, 2200 - (NBEFORE - 1));
    put_samples(&g_log, NBEFORE, NSAMPLES);
    put_footer(&g_log);

    libdc_parsed_dive_t dive;
    assert(parse(&g_log, &dive) == 0);
    expect_whole_dive(&dive);
    assert(dive.gasmix_count == 1);
    assert(dive.tanks[0].gasmix == 0);
    assert(dive.samples[NSAMPLES - 1].gasmix == 0);
    release(&dive);
    printf("  PASS: a transmitter on an unlisted slot keeps its pressure\n");
}

static void test_gas_edit_leaves_an_early_tank_on_its_gas(void) {
    for (int early = 0; early < 2; early++) {
        put_header(&g_log);
        if (early) put_transmitter(&g_log, 0, 2200); /* ahead of the gas list */
        put_gas(&g_log, 0, 32, 1);
        put_depth(&g_log);
        put_transmitter(&g_log, 0, 2100);
        put_depth(&g_log);
        put_gas(&g_log, 0, 28, 1);
        put_transmitter(&g_log, 0, 2000);
        put_depth(&g_log);

        libdc_parsed_dive_t dive;
        assert(parse(&g_log, &dive) == 0);
        assert(dive.tank_count == 1);
        assert(near(dive.gasmixes[dive.tanks[0].gasmix].oxygen, 0.32));
        release(&dive);
    }
    printf("  PASS: a gas edit leaves an early tank on its gas\n");
}

static void test_gas_edited_before_the_dive_is_no_switch(void) {
    put_header(&g_log);
    put_gas(&g_log, 0, 32, 1);
    put_gas(&g_log, 1, 50, 1);
    put_gas(&g_log, 1, 45, 1); /* GAS2 again, still ahead of the first depth */
    put_depth(&g_log);
    put_depth(&g_log);

    libdc_parsed_dive_t dive;
    assert(parse(&g_log, &dive) == 0);
    assert(dive.gasmix_count == 2);
    assert(near(dive.gasmixes[1].oxygen, 0.45));
    assert(dive.samples[0].gasmix == UINT32_MAX);
    release(&dive);
    printf("  PASS: a gas edited before the dive is no switch\n");
}

static void test_edited_diluent_is_still_a_diluent(void) {
    for (int edited = 0; edited < 2; edited++) {
        put_header(&g_log);
        g_log.data[HEADER_MODE] = MODE_CCR;
        put_gas(&g_log, 0, 50, 1); /* GAS1: the bailout */
        put_gas(&g_log, 5, 10, 1); /* DIL1 */
        put_gas(&g_log, 6, 18, 1); /* DIL2: not edited */
        for (unsigned int i = 0; i < 6; i++) {
            put_depth(&g_log);
            if (edited && i == 3) put_gas(&g_log, 5, 12, 1);
            put_transmitter(&g_log, 5, 2200 - i);
        }

        libdc_parsed_dive_t dive;
        assert(parse(&g_log, &dive) == 0);
        assert(dive.dive_mode == DC_DIVEMODE_CCR);
        assert(dive.gasmix_count == (edited ? 4u : 3u));
        /* Without an edit the app works out the diluent, as before. */
        const unsigned int usage = edited ? DC_USAGE_DILUENT : DC_USAGE_NONE;
        assert(dive.gasmixes[0].usage == DC_USAGE_NONE);
        for (unsigned int i = 1; i < dive.gasmix_count; i++)
            assert(dive.gasmixes[i].usage == usage);
        assert(dive.samples[2].gasmix == 1);
        assert(dive.samples[5].gasmix == (edited ? 3u : 1u));
        release(&dive);
    }
    printf("  PASS: an edited diluent is still a diluent\n");
}

static void test_full_gas_list_has_room_for_edits(void) {
    put_header(&g_log);
    for (unsigned char slot = 0; slot < 8; slot++) put_gas(&g_log, slot, 21 + slot, 0);
    put_depth(&g_log);
    for (unsigned char i = 0; i < 6; i++) {
        put_gas(&g_log, 0, 40 + i, 1);
        put_depth(&g_log);
    }

    libdc_parsed_dive_t dive;
    assert(parse(&g_log, &dive) == 0);
    assert(dive.sample_count == 7);
    assert(dive.gasmix_count == 14);
    assert(near(dive.gasmixes[dive.samples[6].gasmix].oxygen, 0.45));
    release(&dive);
    printf("  PASS: a full gas list has room for edits\n");
}

static void test_transmitter_on_an_unlisted_slot_keeps_the_gas_switch(void) {
    put_header(&g_log);
    put_gas(&g_log, 0, 32, 1);
    put_gas(&g_log, 1, 50, 1);
    for (unsigned int i = 0; i < 6; i++) {
        put_depth(&g_log);
        if (i == 3) put_gas(&g_log, 1, 50, 1); /* switch to GAS2 */
        put_transmitter(&g_log, 0, 2200 - i);
        put_transmitter_id(&g_log, 3, 1900 - i, 0x0777); /* GAS4: not listed */
    }

    libdc_parsed_dive_t dive;
    assert(parse(&g_log, &dive) == 0);
    assert(dive.sample_count == 6);
    for (unsigned int i = 0; i < 6; i++) {
        assert(dive.samples[i].gasmix == (i < 3 ? 0u : 1u));
        assert(near(dive.samples[i].tank_pressure[1], 190.0 - i / 10.0));
    }
    assert(dive.tank_count == 2);
    assert(dive.tanks[0].gasmix == 0);
    assert(dive.tanks[1].gasmix == UINT32_MAX);
    release(&dive);
    printf("  PASS: a transmitter on an unlisted slot keeps the gas switch\n");
}

static void test_record_of_another_size_is_passed_over(void) {
    const unsigned char sgc[] = {ID_SGC, 6, 45, 0, 0, 0};
    put_start(&g_log);
    put_samples(&g_log, 0, NBEFORE);
    put(&g_log, sgc, sizeof(sgc));
    put_samples(&g_log, NBEFORE, NSAMPLES);
    put_footer(&g_log);

    libdc_parsed_dive_t dive;
    assert(parse(&g_log, &dive) == 0);
    expect_whole_dive(&dive);
    release(&dive);
    printf("  PASS: a record of another size is passed over\n");
}

/* A longer record holds a value where the normal size would end, and any
   value can look like the type and length of a record. */
static void test_longer_record_may_hold_any_value(void) {
    put_start(&g_log);
    for (unsigned int i = 0; i < 100; i++) {
        unsigned int value = 1060 - i; /* passes 0x0414: an ID_SGC of 4 bytes */
        const unsigned char trim[] = {ID_TRIM, 8, 45, 0, value & 0xFF, (value >> 8) & 0xFF, 0, 0};
        put_depth(&g_log);
        put(&g_log, trim, sizeof(trim));
        put_transmitter(&g_log, 0, 2200 - i);
    }
    put_footer(&g_log);

    libdc_parsed_dive_t dive;
    assert(parse(&g_log, &dive) == 0);
    assert(dive.sample_count == 100);
    release(&dive);
    printf("  PASS: a longer record may hold any value\n");
}

/* A record that is too short, with a good record both at its own end and at
   its normal end. It is either a damaged length, with a value behind it that
   looks like a depth record, or a type that became shorter. Only a type that
   keeps the shorter size is passed over. */
static void test_short_record_must_repeat(void) {
    const unsigned char damaged[] = {ID_TANK_TRANSMITTER, 4, 1, 0, ID_DEPTH, 4, 0, 0};
    put_start(&g_log);
    put_samples(&g_log, 0, 10);
    put(&g_log, damaged, sizeof(damaged));
    put_samples(&g_log, 10, 20);
    put_footer(&g_log);

    libdc_parsed_dive_t dive;
    assert(parse(&g_log, &dive) != 0);
    release(&dive);

    put_start(&g_log);
    for (unsigned int i = 0; i < 20; i++) {
        put_depth(&g_log);
        put_zeros(&g_log, ID_TANK_TRANSMITTER, 4);
        put_transmitter(&g_log, 0, 2200 - i);
    }
    put_footer(&g_log);
    assert(parse(&g_log, &dive) == 0);
    assert(dive.sample_count == 20);
    release(&dive);
    printf("  PASS: a short record is passed over only if it repeats\n");
}

/* A log that stops making sense at 36 minutes. */
static void put_unreadable(log_t *log, const unsigned char *bytes, size_t n) {
    put_start(log);
    put_samples(log, 0, NBEFORE);
    put(log, bytes, n);
    put_samples(log, NBEFORE, NSAMPLES);
    put_footer(log);
}

static void count_warnings(dc_context_t *context, dc_loglevel_t loglevel, const char *file,
                           unsigned int line, const char *function, const char *message,
                           void *userdata) {
    (void)context; (void)file; (void)line; (void)function; (void)message;
    if (loglevel == DC_LOGLEVEL_WARNING) (*(unsigned int *)userdata)++;
}

static dc_descriptor_t *symbios_descriptor(dc_context_t *context) {
    dc_iterator_t *iterator = NULL;
    dc_descriptor_t *descriptor = NULL;
    assert(dc_descriptor_iterator_new(&iterator, context) == DC_STATUS_SUCCESS);
    while (dc_iterator_next(iterator, &descriptor) == DC_STATUS_SUCCESS) {
        if (dc_descriptor_get_type(descriptor) == DC_FAMILY_HALCYON_SYMBIOS) break;
        dc_descriptor_free(descriptor);
        descriptor = NULL;
    }
    dc_iterator_free(iterator);
    assert(descriptor != NULL);
    return descriptor;
}

/* What a download reads, field by field, from a log that fails part way. */
static void expect_summary_of_what_was_read(const log_t *log) {
    dc_context_t *context = NULL;
    dc_parser_t *parser = NULL;
    assert(dc_context_new(&context) == DC_STATUS_SUCCESS);
    dc_descriptor_t *descriptor = symbios_descriptor(context);
    assert(dc_parser_new2(&parser, context, descriptor, log->data, log->size) ==
           DC_STATUS_SUCCESS);

    /* The clock first, as the wrapper asks for it: nothing is cached yet. */
    dc_datetime_t dt = {0};
    assert(dc_parser_get_datetime(parser, &dt) == DC_STATUS_SUCCESS);
    assert(dt.year == 2026 && dt.month == 12 && dt.day == 28 && dt.hour == 14);

    unsigned int divetime = 0;
    assert(dc_parser_get_field(parser, DC_FIELD_DIVETIME, 0, &divetime) == DC_STATUS_SUCCESS);
    assert(divetime == 36 * 60);

    double maxdepth = 0;
    assert(dc_parser_get_field(parser, DC_FIELD_MAXDEPTH, 0, &maxdepth) == DC_STATUS_SUCCESS);
    assert(near(maxdepth, 20.0));

    unsigned int ntanks = 0;
    assert(dc_parser_get_field(parser, DC_FIELD_TANK_COUNT, 0, &ntanks) == DC_STATUS_SUCCESS);
    assert(ntanks == 1);

    /* The walk itself still says the log is not whole. */
    assert(dc_parser_samples_foreach(parser, NULL, NULL) == DC_STATUS_DATAFORMAT);

    dc_parser_destroy(parser);
    dc_descriptor_free(descriptor);
    dc_context_free(context);
}

static void test_record_type_of_another_size_warns_once(void) {
    const unsigned char sgc[] = {ID_SGC, 6, 45, 0, 0, 0};
    put_start(&g_log);
    for (unsigned int i = 0; i < 100; i++) {
        put_samples(&g_log, i, i + 1);
        put(&g_log, sgc, sizeof(sgc));
    }

    unsigned int warnings = 0;
    dc_context_t *context = NULL;
    dc_parser_t *parser = NULL;
    assert(dc_context_new(&context) == DC_STATUS_SUCCESS);
    dc_context_set_loglevel(context, DC_LOGLEVEL_WARNING);
    dc_context_set_logfunc(context, count_warnings, &warnings);
    dc_descriptor_t *descriptor = symbios_descriptor(context);
    assert(dc_parser_new2(&parser, context, descriptor, g_log.data, g_log.size) ==
           DC_STATUS_SUCCESS);
    assert(dc_parser_samples_foreach(parser, NULL, NULL) == DC_STATUS_SUCCESS);
    assert(warnings == 1);
    dc_parser_destroy(parser);
    dc_descriptor_free(descriptor);
    dc_context_free(context);
    printf("  PASS: a record type of another size warns once\n");
}

/* One damaged length byte, tried at every record with every value. The size
   of a type is fixed within a log, so a length that differs is damage: the
   parse may not succeed with samples missing. */
static void test_damaged_length_never_loses_samples_silently(void) {
    static log_t whole, damaged;
    put_start(&whole);
    put_samples(&whole, 0, 20);
    put_footer(&whole);
    for (size_t offset = 0; offset < whole.size; offset += whole.data[offset + 1]) {
        for (unsigned int length = 0; length < 256; length++) {
            damaged = whole;
            damaged.data[offset + 1] = (unsigned char)length;
            libdc_parsed_dive_t dive;
            if (parse(&damaged, &dive) == 0) assert(dive.sample_count == 20);
            release(&dive);
        }
    }
    printf("  PASS: a damaged length never loses samples silently\n");
}

static void count_depths(dc_sample_type_t type, const dc_sample_value_t *value, void *userdata) {
    (void)value;
    if (type == DC_SAMPLE_DEPTH) (*(unsigned int *)userdata)++;
}

/* The same damage in logs whose records are not all of a known type and
   size. Only records of the size their type should have are damaged: nothing
   says what size another one should be. */
static void test_damaged_length_next_to_odd_records(void) {
    static log_t whole, damaged;
    dc_context_t *context = NULL;
    assert(dc_context_new(&context) == DC_STATUS_SUCCESS);
    dc_context_set_loglevel(context, DC_LOGLEVEL_NONE);
    dc_descriptor_t *descriptor = symbios_descriptor(context);

    const unsigned char odd[][2] = {
        {ID_GF_DATA, 6}, /* the old size, before log version 1.12 */
        {ID_TRIM, 6},
        {ID_UNKNOWN, 4},
    };
    for (size_t k = 0; k < sizeof(odd) / sizeof(odd[0]); k++) {
        put_start(&whole);
        for (unsigned int i = 0; i < 20; i++) {
            put_depth(&whole);
            /* Each once in the log. The old ID_GF_DATA size is known from the
               start, the other two only once they were seen. */
            if (i == (k == 0 ? 0u : 5u)) put_zeros(&whole, ID_SGC, 4);
            if (i == 10) put_zeros(&whole, ID_GPS, 12);
            put_zeros(&whole, odd[k][0], odd[k][1]);
            put_transmitter(&whole, 0, 2200 - i);
        }
        put_footer(&whole);

        for (size_t offset = 0; offset < whole.size; offset += whole.data[offset + 1]) {
            if (whole.data[offset] == odd[k][0] && odd[k][0] != ID_GF_DATA) continue;
            for (unsigned int length = 0; length < 256; length++) {
                damaged = whole;
                damaged.data[offset + 1] = (unsigned char)length;
                dc_parser_t *parser = NULL;
                unsigned int depths = 0;
                assert(dc_parser_new2(&parser, context, descriptor, damaged.data, damaged.size) ==
                       DC_STATUS_SUCCESS);
                if (dc_parser_samples_foreach(parser, count_depths, &depths) == DC_STATUS_SUCCESS)
                    assert(depths == 20);
                dc_parser_destroy(parser);
            }
        }
    }
    dc_descriptor_free(descriptor);
    dc_context_free(context);
    printf("  PASS: a damaged length next to odd records is an error\n");
}

/* What was not read is an error, not a zero. */
static void test_unreadable_log_has_no_made_up_summary(void) {
    const unsigned char zero[] = {0x00, 0x00};
    for (int header = 0; header < 2; header++) {
        g_log.size = 0;
        if (header) put_header(&g_log);
        put(&g_log, zero, sizeof(zero));
        put_samples(&g_log, 0, 10);

        dc_context_t *context = NULL;
        assert(dc_context_new(&context) == DC_STATUS_SUCCESS);
        dc_context_set_loglevel(context, DC_LOGLEVEL_NONE);
        dc_descriptor_t *descriptor = symbios_descriptor(context);
        dc_parser_t *parser = NULL;
        assert(dc_parser_new2(&parser, context, descriptor, g_log.data, g_log.size) ==
               DC_STATUS_SUCCESS);

        /* The header holds the clock and the mode. */
        const dc_status_t known = header ? DC_STATUS_SUCCESS : DC_STATUS_DATAFORMAT;
        dc_datetime_t dt = {0};
        dc_divemode_t mode = DC_DIVEMODE_OC;
        assert(dc_parser_get_datetime(parser, &dt) == known);
        assert(dc_parser_get_field(parser, DC_FIELD_DIVEMODE, 0, &mode) == known);

        unsigned int count = 0;
        double maxdepth = 0;
        assert(dc_parser_get_field(parser, DC_FIELD_DIVETIME, 0, &count) == DC_STATUS_DATAFORMAT);
        assert(dc_parser_get_field(parser, DC_FIELD_MAXDEPTH, 0, &maxdepth) == DC_STATUS_DATAFORMAT);
        assert(dc_parser_get_field(parser, DC_FIELD_GASMIX_COUNT, 0, &count) == DC_STATUS_DATAFORMAT);
        assert(dc_parser_get_field(parser, DC_FIELD_TANK_COUNT, 0, &count) == DC_STATUS_DATAFORMAT);

        dc_parser_destroy(parser);
        dc_descriptor_free(descriptor);
        dc_context_free(context);
    }
    printf("  PASS: an unreadable log has no made up summary\n");
}

static void test_unreadable_log_keeps_its_summary(void) {
    const unsigned char zero[] = {0x00, 0x00};
    const unsigned char trim[] = {ID_TRIM, 6, 45, 0, 0, 0}; /* was 4 until now */
    const unsigned char depth[] = {ID_DEPTH, 6, 0xD0, 0x07, 0, 0};

    put_unreadable(&g_log, zero, sizeof(zero));
    expect_summary_of_what_was_read(&g_log);
    libdc_parsed_dive_t dive;
    assert(parse(&g_log, &dive) != 0); /* a re-parse still refuses it */
    release(&dive);

    put_unreadable(&g_log, depth, sizeof(depth));
    expect_summary_of_what_was_read(&g_log);

    put_unreadable(&g_log, trim, sizeof(trim));
    expect_summary_of_what_was_read(&g_log);

    /* Cut off inside the record that follows 36 minutes. */
    put_start(&g_log);
    put_samples(&g_log, 0, NBEFORE);
    put(&g_log, depth, 3);
    expect_summary_of_what_was_read(&g_log);
    printf("  PASS: an unreadable log keeps the summary of what was read\n");
}

int main(void) {
    printf("test_halcyon_symbios_record_errors\n");
    test_plain_dive();
    test_gas_edited_during_the_dive();
    test_gas_edited_back_is_the_first_gas();
    test_gas_edited_before_the_dive_is_one_gas();
    test_gas_edited_before_the_dive_is_no_switch();
    test_gas_edit_leaves_an_early_tank_on_its_gas();
    test_edited_diluent_is_still_a_diluent();
    test_full_gas_list_has_room_for_edits();
    test_transmitter_on_an_unlisted_slot_keeps_its_pressure();
    test_transmitter_on_an_unlisted_slot_keeps_the_gas_switch();
    test_record_of_another_size_is_passed_over();
    test_record_type_of_another_size_warns_once();
    test_longer_record_may_hold_any_value();
    test_short_record_must_repeat();
    test_damaged_length_never_loses_samples_silently();
    test_damaged_length_next_to_odd_records();
    test_unreadable_log_keeps_its_summary();
    test_unreadable_log_has_no_made_up_summary();
    return 0;
}
