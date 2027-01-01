// Pins which self-reported models may relabel a computer (issue #422).
// Linked against the real descriptor table: the rows, families and model
// codes under test are libdivecomputer's own, not copies.
#include <assert.h>
#include <stdio.h>
#include <string.h>

#include "libdc_wrapper.h"

static void test_cressi_goa_model_code_relabels(void) {
    char out[64] = "untouched";
    // The Cressi adapter advertises "1_..." (Cartesio); the version block
    // says model 4.
    assert(libdc_resolve_reported_product("Cressi", "Cartesio", 1, 4,
                                          out, sizeof(out)) == 1);
    assert(strcmp(out, "Donatello") == 0);
    assert(libdc_resolve_reported_product("Cressi", "Cartesio", 1, 10,
                                          out, sizeof(out)) == 1);
    assert(strcmp(out, "Nepto") == 0);
    printf("PASS: test_cressi_goa_model_code_relabels\n");
}

static void test_same_model_is_no_relabel(void) {
    char out[64] = "untouched";
    assert(libdc_resolve_reported_product("Cressi", "Donatello", 4, 4,
                                          out, sizeof(out)) == 0);
    assert(strcmp(out, "untouched") == 0);
    printf("PASS: test_same_model_is_no_relabel\n");
}

static void test_unknown_goa_model_code_keeps_label(void) {
    char out[64] = "untouched";
    // No Goa row has model 7: a future model must not be guessed at.
    assert(libdc_resolve_reported_product("Cressi", "Cartesio", 1, 7,
                                          out, sizeof(out)) == 0);
    assert(strcmp(out, "untouched") == 0);
    printf("PASS: test_unknown_goa_model_code_keeps_label\n");
}

// Issue #5877: a Perdix AI advertises plain "Perdix", so the scan opens the
// download with the Perdix row (model 5). The Petrel family reads its model
// from the computer (RDBI 0x8060) in the descriptor table's code space.
static void test_shearwater_model_code_relabels(void) {
    char out[64] = "untouched";
    assert(libdc_resolve_reported_product("Shearwater", "Perdix", 5, 6,
                                          out, sizeof(out)) == 1);
    assert(strcmp(out, "Perdix AI") == 0);
    // A Petrel 2 advertises "Petrel" and reports the Petrel's code, 3: no
    // relabel, so the row the diver picked stays.
    char same[64] = "untouched";
    assert(libdc_resolve_reported_product("Shearwater", "Petrel 2", 3, 3,
                                          same, sizeof(same)) == 0);
    assert(strcmp(same, "untouched") == 0);
    printf("PASS: test_shearwater_model_code_relabels\n");
}

// Codes 3 (Petrel, Petrel 2) and 12 (Tern, Tern TX) are shared. Only a row
// that shares a transport with the opening one can be the device, and a
// code that still names two rows is not guessed at.
static void test_shared_shearwater_model_code(void) {
    char out[64] = "untouched";
    // Opened as the BLE-only Perdix AI: of the code-3 rows only the Petrel 2
    // speaks BLE.
    assert(libdc_resolve_reported_product("Shearwater", "Perdix AI", 6, 3,
                                          out, sizeof(out)) == 1);
    assert(strcmp(out, "Petrel 2") == 0);
    char ambiguous[64] = "untouched";
    // Opened as the Perdix (serial, Bluetooth, BLE): both code-3 rows fit.
    assert(libdc_resolve_reported_product("Shearwater", "Perdix", 5, 3,
                                          ambiguous, sizeof(ambiguous)) == 0);
    // Tern and Tern TX are both BLE-only.
    assert(libdc_resolve_reported_product("Shearwater", "Perdix", 5, 12,
                                          ambiguous, sizeof(ambiguous)) == 0);
    assert(strcmp(ambiguous, "untouched") == 0);
    printf("PASS: test_shared_shearwater_model_code\n");
}

static void test_unknown_shearwater_model_code_keeps_label(void) {
    char out[64] = "untouched";
    // No Shearwater row has model 99: a future model must not be guessed at.
    assert(libdc_resolve_reported_product("Shearwater", "Perdix", 5, 99,
                                          out, sizeof(out)) == 0);
    assert(strcmp(out, "untouched") == 0);
    printf("PASS: test_unknown_shearwater_model_code_keeps_label\n");
}

// Issue #5294: a Genius scanned before its Bluetooth name was known is saved
// as a Smart, the first Mares row. The Icon HD family reads its model from
// the version packet in the descriptor table's code space.
static void test_mares_iconhd_model_code_relabels(void) {
    char out[64] = "untouched";
    assert(libdc_resolve_reported_product("Mares", "Smart", 0x10, 0x1C,
                                          out, sizeof(out)) == 1);
    assert(strcmp(out, "Genius") == 0);

    char same[64] = "untouched";
    // A real Smart keeps its name.
    assert(libdc_resolve_reported_product("Mares", "Smart", 0x10, 0x10,
                                          same, sizeof(same)) == 0);
    // Codes 0x18 (Puck Pro, Puck Pro +) and 0x35 (Puck 4, Puck Lite and two
    // more) name several rows, so neither is guessed at.
    assert(libdc_resolve_reported_product("Mares", "Smart", 0x10, 0x18,
                                          same, sizeof(same)) == 0);
    assert(libdc_resolve_reported_product("Mares", "Smart", 0x10, 0x35,
                                          same, sizeof(same)) == 0);
    // The backend reports 0 for a name it does not know.
    assert(libdc_resolve_reported_product("Mares", "Smart", 0x10, 0,
                                          same, sizeof(same)) == 0);
    assert(strcmp(same, "untouched") == 0);
    printf("PASS: test_mares_iconhd_model_code_relabels\n");
}

static void test_other_families_never_relabel(void) {
    char out[64] = "untouched";
    // Cressi Leonardo is a different family; its model 4 row (Giotto) must
    // not be reachable through a DEVINFO model.
    assert(libdc_resolve_reported_product("Cressi", "Leonardo", 1, 4,
                                          out, sizeof(out)) == 0);
    // The Shearwater Predator is its own family: a Perdix AI's code reported
    // through it must not reach the Petrel family's rows.
    assert(libdc_resolve_reported_product("Shearwater", "Predator", 2, 6,
                                          out, sizeof(out)) == 0);
    assert(strcmp(out, "untouched") == 0);
    printf("PASS: test_other_families_never_relabel\n");
}

static void test_bad_arguments(void) {
    char out[64] = "untouched";
    assert(libdc_resolve_reported_product(NULL, "Cartesio", 1, 4,
                                          out, sizeof(out)) == 0);
    assert(libdc_resolve_reported_product("Cressi", NULL, 1, 4,
                                          out, sizeof(out)) == 0);
    assert(libdc_resolve_reported_product("Cressi", "Cartesio", 1, 4,
                                          NULL, 64) == 0);
    assert(libdc_resolve_reported_product("Nobody", "Nothing", 1, 4,
                                          out, sizeof(out)) == 0);
    // The app matches descriptors by EXACT product string, so a truncated
    // name is worse than none.
    char tiny[4] = "abc";
    assert(libdc_resolve_reported_product("Cressi", "Cartesio", 1, 4,
                                          tiny, sizeof(tiny)) == 0);
    assert(strcmp(tiny, "abc") == 0);
    assert(strcmp(out, "untouched") == 0);
    printf("PASS: test_bad_arguments\n");
}

int main(void) {
    test_cressi_goa_model_code_relabels();
    test_same_model_is_no_relabel();
    test_unknown_goa_model_code_keeps_label();
    test_shearwater_model_code_relabels();
    test_shared_shearwater_model_code();
    test_unknown_shearwater_model_code_keeps_label();
    test_mares_iconhd_model_code_relabels();
    test_other_families_never_relabel();
    test_bad_arguments();
    printf("All reported product tests passed.\n");
    return 0;
}
