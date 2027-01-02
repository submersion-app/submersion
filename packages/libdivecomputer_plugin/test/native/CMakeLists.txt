cmake_minimum_required(VERSION 3.18)
project(libdc_wrapper_tests LANGUAGES C CXX)

set(WRAPPER_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../macos/Classes")
set(LIBDC_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../third_party/libdivecomputer")
set(CONFIG_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../macos/config")

# Test the wrapper struct definitions and sentinel conventions.
add_executable(test_dive_converter
    test_dive_converter.c
)
target_include_directories(test_dive_converter PRIVATE
    ${WRAPPER_DIR}
    ${LIBDC_DIR}/include
    ${CONFIG_DIR}
)

add_executable(test_serial_callbacks
    test_serial_callbacks.c
)
target_include_directories(test_serial_callbacks PRIVATE
    ${WRAPPER_DIR}
    ${LIBDC_DIR}/include
    ${CONFIG_DIR}
)

add_executable(test_descriptor_matcher
    test_descriptor_matcher.c
)
target_include_directories(test_descriptor_matcher PRIVATE
    ${WRAPPER_DIR}
    ${LIBDC_DIR}/include
    ${CONFIG_DIR}
)

# Integration test: links the real libdivecomputer descriptor table so it
# exercises libdc_descriptor_match end-to-end (BLE name -> descriptor). The
# minimal source set below is everything the matcher transitively needs from
# libdivecomputer.
add_executable(test_descriptor_match_integration
    test_descriptor_match_integration.c
    ${WRAPPER_DIR}/libdc_wrapper.c
    ${LIBDC_DIR}/src/descriptor.c
    ${LIBDC_DIR}/src/iterator.c
    ${LIBDC_DIR}/src/array.c
    ${LIBDC_DIR}/src/platform.c
    ${LIBDC_DIR}/src/version.c
)
target_include_directories(test_descriptor_match_integration PRIVATE
    ${WRAPPER_DIR}
    ${LIBDC_DIR}/include
    ${CONFIG_DIR}
)

# Integration test: the USB HID descriptor queries (issue #1271). Links the
# real descriptor table so dc_descriptor_filter's vendor/product id lists are
# the ones under test, not a copy of them. Same minimal source set as the
# matcher integration test above.
add_executable(test_usbhid_descriptor_match
    test_usbhid_descriptor_match.c
    ${WRAPPER_DIR}/libdc_wrapper.c
    ${LIBDC_DIR}/src/descriptor.c
    ${LIBDC_DIR}/src/iterator.c
    ${LIBDC_DIR}/src/array.c
    ${LIBDC_DIR}/src/platform.c
    ${LIBDC_DIR}/src/version.c
)
target_include_directories(test_usbhid_descriptor_match PRIVATE
    ${WRAPPER_DIR}
    ${LIBDC_DIR}/include
    ${CONFIG_DIR}
)

# Regression test for issue #2837: the descriptor catalog every platform builds
# must not advertise libdivecomputer's raw USB transport, which no bridge can
# drive. Links the real descriptor table, like the HID test above.
add_executable(test_descriptor_iterator_transports
    test_descriptor_iterator_transports.c
    ${WRAPPER_DIR}/libdc_wrapper.c
    ${LIBDC_DIR}/src/descriptor.c
    ${LIBDC_DIR}/src/iterator.c
    ${LIBDC_DIR}/src/array.c
    ${LIBDC_DIR}/src/platform.c
    ${LIBDC_DIR}/src/version.c
)
target_include_directories(test_descriptor_iterator_transports PRIVATE
    ${WRAPPER_DIR}
    ${LIBDC_DIR}/include
    ${CONFIG_DIR}
)

# Issue #2902: the catalog says which backends deliver dives oldest-first, so
# the app only treats a partial download as a resume point when it is one.
add_executable(test_descriptor_delivery_order
    test_descriptor_delivery_order.c
    ${WRAPPER_DIR}/libdc_wrapper.c
    ${LIBDC_DIR}/src/descriptor.c
    ${LIBDC_DIR}/src/iterator.c
    ${LIBDC_DIR}/src/array.c
    ${LIBDC_DIR}/src/platform.c
    ${LIBDC_DIR}/src/version.c
)
target_include_directories(test_descriptor_delivery_order PRIVATE
    ${WRAPPER_DIR}
    ${LIBDC_DIR}/include
    ${CONFIG_DIR}
)

# Issue #422: the Cressi Goa BLE backend reads its version block through
# DC_IOCTL_BLE_CHARACTERISTIC_READ. Every platform bridge decodes and fills
# that request with the shared helpers pinned here.
add_executable(test_ble_characteristic_read
    test_ble_characteristic_read.c
    ${WRAPPER_DIR}/libdc_wrapper.c
    ${LIBDC_DIR}/src/descriptor.c
    ${LIBDC_DIR}/src/iterator.c
    ${LIBDC_DIR}/src/array.c
    ${LIBDC_DIR}/src/platform.c
    ${LIBDC_DIR}/src/version.c
)
target_include_directories(test_ble_characteristic_read PRIVATE
    ${WRAPPER_DIR}
    ${LIBDC_DIR}/include
    ${CONFIG_DIR}
)

# Issue #422: which self-reported DEVINFO models may relabel a computer.
add_executable(test_reported_product
    test_reported_product.c
    ${WRAPPER_DIR}/libdc_wrapper.c
    ${LIBDC_DIR}/src/descriptor.c
    ${LIBDC_DIR}/src/iterator.c
    ${LIBDC_DIR}/src/array.c
    ${LIBDC_DIR}/src/platform.c
    ${LIBDC_DIR}/src/version.c
)
target_include_directories(test_reported_product PRIVATE
    ${WRAPPER_DIR}
    ${LIBDC_DIR}/include
    ${CONFIG_DIR}
)

# Regression test for issue #280: hw_ostc3_read must accumulate the bytes each
# read actually returns, not assume every dc_iostream_read filled the full
# request (false for the one-notification-per-read BLE transport). The test
# #includes hw_ostc3.c to reach the static read helper, so it links that
# driver's transitive leaf dependencies + the private headers under src/.
# device.c is deliberately NOT linked: its dc_device_open switch-dispatches to
# ~40 driver *_device_open functions and would pull in the whole library; the
# few device-private symbols hw_ostc3.c references from functions this test
# never calls are stubbed in test_hw_ostc3_read.c instead.
add_executable(test_hw_ostc3_read
    test_hw_ostc3_read.c
    ${LIBDC_DIR}/src/iostream.c
    ${LIBDC_DIR}/src/custom.c
    ${LIBDC_DIR}/src/array.c
    ${LIBDC_DIR}/src/context.c
    ${LIBDC_DIR}/src/buffer.c
    ${LIBDC_DIR}/src/aes.c
    ${LIBDC_DIR}/src/packet.c
    ${LIBDC_DIR}/src/common.c
    ${LIBDC_DIR}/src/platform.c
    # ringbuffer.c: hw_ostc3.c gained a ringbuffer_distance() dependency in the
    # upstream frog/ostc3 integration merged for Perdix 3 V2 support.
    ${LIBDC_DIR}/src/ringbuffer.c
)
target_include_directories(test_hw_ostc3_read PRIVATE
    ${WRAPPER_DIR}
    ${LIBDC_DIR}/include
    ${LIBDC_DIR}/src
    ${CONFIG_DIR}
)

# Regression test for issue #480: shearwater_petrel_device_foreach must
# deliver dives oldest first (so the newest-fingerprint resume point works
# after a partial BLE download), preserve manifest records behind deleted
# (0x5A23) entries, and keep exact progress accounting. The test #includes
# shearwater_petrel.c to reach the static foreach and mocks the whole
# shearwater_common transport layer, so only leaf dependencies are linked.
add_executable(test_shearwater_petrel_foreach
    test_shearwater_petrel_foreach.c
    ${LIBDC_DIR}/src/array.c
    ${LIBDC_DIR}/src/buffer.c
    ${LIBDC_DIR}/src/context.c
    ${LIBDC_DIR}/src/common.c
    ${LIBDC_DIR}/src/platform.c
)
target_include_directories(test_shearwater_petrel_foreach PRIVATE
    ${WRAPPER_DIR}
    ${LIBDC_DIR}/include
    ${LIBDC_DIR}/src
    ${CONFIG_DIR}
)

# Regression test for issue #766: shearwater_common_download must decode a
# NAK'd init request (a well-formed device refusal) as DC_STATUS_UNSUPPORTED
# instead of the generic DC_STATUS_PROTOCOL, so the petrel foreach loop can
# skip refused records rather than aborting the whole pass. The test #includes
# shearwater_common.c to drive the real SLIP framing over a mock BLE iostream,
# so only leaf dependencies are linked.
add_executable(test_shearwater_common_download
    test_shearwater_common_download.c
    ${LIBDC_DIR}/src/iostream.c
    ${LIBDC_DIR}/src/custom.c
    ${LIBDC_DIR}/src/array.c
    ${LIBDC_DIR}/src/buffer.c
    ${LIBDC_DIR}/src/context.c
    ${LIBDC_DIR}/src/common.c
    ${LIBDC_DIR}/src/platform.c
    # datetime.c: the #included shearwater_common.c also carries the timesync
    # helpers, which call dc_datetime_mktime.
    ${LIBDC_DIR}/src/datetime.c
)
target_include_directories(test_shearwater_common_download PRIVATE
    ${WRAPPER_DIR}
    ${LIBDC_DIR}/include
    ${LIBDC_DIR}/src
    ${CONFIG_DIR}
)

# Regression test for issue #285: the Scubapro G2 HUD download over BLE. The
# uwatec_smart driver keeps `transferred - 1` bytes of every read as payload
# and cannot re-frame a read carrying several notifications (G2 firmware 1.4+
# no longer puts a length in the first byte), so the transport's
# one-notification-per-read guarantee is load-bearing. The test replays the
# HUD's real handshake through the #included driver over a scripted BLE
# iostream: packet-preserving reads complete the download, coalesced reads
# fail with PROTOCOL (the macOS -8), and a lost notification times out after
# the last packet (the Android -7). Leaf dependencies only; device.c symbols
# are stubbed in the test for the same reason as test_hw_ostc3_read.
add_executable(test_uwatec_smart_ble_download
    test_uwatec_smart_ble_download.c
    ${LIBDC_DIR}/src/iostream.c
    ${LIBDC_DIR}/src/custom.c
    ${LIBDC_DIR}/src/array.c
    ${LIBDC_DIR}/src/buffer.c
    ${LIBDC_DIR}/src/context.c
    ${LIBDC_DIR}/src/common.c
    ${LIBDC_DIR}/src/platform.c
    # datetime.c: the dump stamps the clock event with dc_datetime_now.
    ${LIBDC_DIR}/src/datetime.c
    # checksum.c: the #included driver's IrDA path (not exercised) links it.
    ${LIBDC_DIR}/src/checksum.c
)
target_include_directories(test_uwatec_smart_ble_download PRIVATE
    ${WRAPPER_DIR}
    ${LIBDC_DIR}/include
    ${LIBDC_DIR}/src
    ${CONFIG_DIR}
)

# test_parse_raw_dive requires the full libdivecomputer + wrapper linked in.
# Use the Windows config on Windows, macOS config otherwise.
if(WIN32)
    set(PLATFORM_CONFIG_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../windows/config")
else()
    set(PLATFORM_CONFIG_DIR "${CONFIG_DIR}")
endif()

# Collect libdivecomputer sources needed for parsing (exclude platform I/O
# files that don't compile cross-platform). CONFIGURE_DEPENDS re-runs the glob
# on every build so the target stays in sync when the submodule adds/removes
# sources, without a manual CMake cache wipe.
file(GLOB LIBDC_ALL_SOURCES CONFIGURE_DEPENDS "${LIBDC_DIR}/src/*.c")
list(FILTER LIBDC_ALL_SOURCES EXCLUDE REGEX "serial_posix\\.c$")
if(NOT WIN32)
    list(FILTER LIBDC_ALL_SOURCES EXCLUDE REGEX "serial_win32\\.c$")
endif()

add_executable(test_parse_raw_dive
    test_parse_raw_dive.c
    ${WRAPPER_DIR}/libdc_wrapper.c
    ${WRAPPER_DIR}/libdc_download.c
    ${LIBDC_ALL_SOURCES}
)
target_include_directories(test_parse_raw_dive PRIVATE
    ${WRAPPER_DIR}
    ${LIBDC_DIR}/include
    ${LIBDC_DIR}/src
    ${PLATFORM_CONFIG_DIR}
)
target_compile_definitions(test_parse_raw_dive PRIVATE HAVE_CONFIG_H)
if(WIN32)
    target_compile_definitions(test_parse_raw_dive PRIVATE _CRT_SECURE_NO_WARNINGS)
    target_link_libraries(test_parse_raw_dive PRIVATE SetupAPI.lib ws2_32.lib)
endif()

# The event-name table is shared by every platform binding, so it is tested
# against the libdivecomputer enum symbols here rather than per platform.
add_executable(test_event_type_names
    test_event_type_names.c
    ${WRAPPER_DIR}/libdc_wrapper.c
    ${WRAPPER_DIR}/libdc_download.c
    ${LIBDC_ALL_SOURCES}
)
target_include_directories(test_event_type_names PRIVATE
    ${WRAPPER_DIR}
    ${LIBDC_DIR}/include
    ${LIBDC_DIR}/src
    ${PLATFORM_CONFIG_DIR}
)
target_compile_definitions(test_event_type_names PRIVATE HAVE_CONFIG_H)
if(WIN32)
    target_compile_definitions(test_event_type_names PRIVATE _CRT_SECURE_NO_WARNINGS)
    target_link_libraries(test_event_type_names PRIVATE SetupAPI.lib ws2_32.lib)
endif()

# The clock sync step after a download (issue #1216) is shared by every
# binding, so its gating and status mapping are pinned here once.
add_executable(test_download_clock_sync
    test_download_clock_sync.c
    ${WRAPPER_DIR}/libdc_wrapper.c
    ${WRAPPER_DIR}/libdc_download.c
    ${LIBDC_ALL_SOURCES}
)
target_include_directories(test_download_clock_sync PRIVATE
    ${WRAPPER_DIR}
    ${LIBDC_DIR}/include
    ${LIBDC_DIR}/src
    ${PLATFORM_CONFIG_DIR}
)
target_compile_definitions(test_download_clock_sync PRIVATE HAVE_CONFIG_H)
if(WIN32)
    target_compile_definitions(test_download_clock_sync PRIVATE _CRT_SECURE_NO_WARNINGS)
    target_link_libraries(test_download_clock_sync PRIVATE SetupAPI.lib ws2_32.lib)
endif()

# The download cutoff (issue #5820) is shared by every binding: which dives
# reach it and which backends stop there are pinned here once.
add_executable(test_download_cutoff
    test_download_cutoff.c
    ${WRAPPER_DIR}/libdc_wrapper.c
    ${WRAPPER_DIR}/libdc_download.c
    ${LIBDC_ALL_SOURCES}
)
target_include_directories(test_download_cutoff PRIVATE
    ${WRAPPER_DIR}
    ${LIBDC_DIR}/include
    ${LIBDC_DIR}/src
    ${PLATFORM_CONFIG_DIR}
)
target_compile_definitions(test_download_cutoff PRIVATE HAVE_CONFIG_H)
if(WIN32)
    target_compile_definitions(test_download_cutoff PRIVATE _CRT_SECURE_NO_WARNINGS)
    target_link_libraries(test_download_cutoff PRIVATE SetupAPI.lib ws2_32.lib)
endif()

# Issue #5820: the log lines naming a download's resume point and any
# transferred dive that was not delivered.
add_executable(test_download_log_lines
    test_download_log_lines.c
    ${WRAPPER_DIR}/libdc_wrapper.c
    ${WRAPPER_DIR}/libdc_download.c
    ${LIBDC_ALL_SOURCES}
)
target_include_directories(test_download_log_lines PRIVATE
    ${WRAPPER_DIR}
    ${LIBDC_DIR}/include
    ${LIBDC_DIR}/src
    ${PLATFORM_CONFIG_DIR}
)
target_compile_definitions(test_download_log_lines PRIVATE HAVE_CONFIG_H)
if(WIN32)
    target_compile_definitions(test_download_log_lines PRIVATE _CRT_SECURE_NO_WARNINGS)
    target_link_libraries(test_download_log_lines PRIVATE SetupAPI.lib ws2_32.lib)
endif()

# Issue #422: the real Cressi Goa backend over a scripted BLE iostream that
# answers the characteristic read ioctl the way every platform bridge does.
add_executable(test_cressi_goa_ble_download
    test_cressi_goa_ble_download.c
    ${WRAPPER_DIR}/libdc_wrapper.c
    ${WRAPPER_DIR}/libdc_download.c
    ${LIBDC_ALL_SOURCES}
)
target_include_directories(test_cressi_goa_ble_download PRIVATE
    ${WRAPPER_DIR}
    ${LIBDC_DIR}/include
    ${LIBDC_DIR}/src
    ${PLATFORM_CONFIG_DIR}
)
target_compile_definitions(test_cressi_goa_ble_download PRIVATE HAVE_CONFIG_H)
if(WIN32)
    target_compile_definitions(test_cressi_goa_ble_download PRIVATE _CRT_SECURE_NO_WARNINGS)
    target_link_libraries(test_cressi_goa_ble_download PRIVATE SetupAPI.lib ws2_32.lib)
endif()

# Issue #2902: the real Halcyon Symbios backend over a scripted BLE iostream
# that loses one block, delivers it late, or goes silent mid-transfer.
add_executable(test_halcyon_symbios_ble_download
    test_halcyon_symbios_ble_download.c
    ${WRAPPER_DIR}/libdc_wrapper.c
    ${WRAPPER_DIR}/libdc_download.c
    ${LIBDC_ALL_SOURCES}
)
target_include_directories(test_halcyon_symbios_ble_download PRIVATE
    ${WRAPPER_DIR}
    ${LIBDC_DIR}/include
    ${LIBDC_DIR}/src
    ${PLATFORM_CONFIG_DIR}
)
target_compile_definitions(test_halcyon_symbios_ble_download PRIVATE HAVE_CONFIG_H)
if(WIN32)
    target_compile_definitions(test_halcyon_symbios_ble_download PRIVATE _CRT_SECURE_NO_WARNINGS)
    target_link_libraries(test_halcyon_symbios_ble_download PRIVATE SetupAPI.lib ws2_32.lib)
endif()

# Regression test for issue #810: the Shearwater parser must report the raw O2
# cell output even when the logged calibration value cannot be trusted. Exercises
# the parser through the public API only, so it needs the full library but not
# the wrapper.
add_executable(test_shearwater_o2_millivolt
    test_shearwater_o2_millivolt.c
    ${LIBDC_ALL_SOURCES}
)
target_include_directories(test_shearwater_o2_millivolt PRIVATE
    ${LIBDC_DIR}/include
    ${LIBDC_DIR}/src
    ${PLATFORM_CONFIG_DIR}
)
target_compile_definitions(test_shearwater_o2_millivolt PRIVATE HAVE_CONFIG_H)
if(WIN32)
    target_compile_definitions(test_shearwater_o2_millivolt PRIVATE _CRT_SECURE_NO_WARNINGS)
    target_link_libraries(test_shearwater_o2_millivolt PRIVATE SetupAPI.lib ws2_32.lib)
endif()

# Issue #4664: Shearwater's Avelo sample record repurposes dive sample bytes
# for buoyancy, gas remaining and the computer's RMV. Public API only.
add_executable(test_shearwater_avelo_samples
    test_shearwater_avelo_samples.c
    ${LIBDC_ALL_SOURCES}
)
target_include_directories(test_shearwater_avelo_samples PRIVATE
    ${LIBDC_DIR}/include
    ${LIBDC_DIR}/src
    ${PLATFORM_CONFIG_DIR}
)
target_compile_definitions(test_shearwater_avelo_samples PRIVATE HAVE_CONFIG_H)
if(WIN32)
    target_compile_definitions(test_shearwater_avelo_samples PRIVATE _CRT_SECURE_NO_WARNINGS)
    target_link_libraries(test_shearwater_avelo_samples PRIVATE SetupAPI.lib ws2_32.lib)
endif()

# Issue #5098: the Halcyon Symbios trim record (a signed byte, degrees),
# reported as DC_SAMPLE_TRIM, and carried by the wrapper.
add_executable(test_halcyon_symbios_trim
    test_halcyon_symbios_trim.c
    ${WRAPPER_DIR}/libdc_wrapper.c
    ${WRAPPER_DIR}/libdc_download.c
    ${LIBDC_ALL_SOURCES}
)
target_include_directories(test_halcyon_symbios_trim PRIVATE
    ${WRAPPER_DIR}
    ${LIBDC_DIR}/include
    ${LIBDC_DIR}/src
    ${PLATFORM_CONFIG_DIR}
)
target_compile_definitions(test_halcyon_symbios_trim PRIVATE HAVE_CONFIG_H)
if(WIN32)
    target_compile_definitions(test_halcyon_symbios_trim PRIVATE _CRT_SECURE_NO_WARNINGS)
    target_link_libraries(test_halcyon_symbios_trim PRIVATE SetupAPI.lib ws2_32.lib)
endif()

# Issue #5064: the Halcyon Symbios gas list keeps only the slots the diver
# turned on (fork patch 0016); a gas switch or transmitter on a slot left out
# brings it back. Goes through the wrapper, as download and re-parse do.
add_executable(test_halcyon_symbios_gas_config
    test_halcyon_symbios_gas_config.c
    ${WRAPPER_DIR}/libdc_wrapper.c
    ${WRAPPER_DIR}/libdc_download.c
    ${LIBDC_ALL_SOURCES}
)
target_include_directories(test_halcyon_symbios_gas_config PRIVATE
    ${WRAPPER_DIR}
    ${LIBDC_DIR}/include
    ${LIBDC_DIR}/src
    ${PLATFORM_CONFIG_DIR}
)
target_compile_definitions(test_halcyon_symbios_gas_config PRIVATE HAVE_CONFIG_H)
if(WIN32)
    target_compile_definitions(test_halcyon_symbios_gas_config PRIVATE _CRT_SECURE_NO_WARNINGS)
    target_link_libraries(test_halcyon_symbios_gas_config PRIVATE SetupAPI.lib ws2_32.lib)
endif()

# Issue #6429: a Halcyon Symbios record the parser cannot use costs only
# itself, not the rest of the dive and its summary (fork patch 0020). Goes through the
# wrapper, as download and re-parse do, and the parser API for the summary.
add_executable(test_halcyon_symbios_record_errors
    test_halcyon_symbios_record_errors.c
    ${WRAPPER_DIR}/libdc_wrapper.c
    ${WRAPPER_DIR}/libdc_download.c
    ${LIBDC_ALL_SOURCES}
)
target_include_directories(test_halcyon_symbios_record_errors PRIVATE
    ${WRAPPER_DIR}
    ${LIBDC_DIR}/include
    ${LIBDC_DIR}/src
    ${PLATFORM_CONFIG_DIR}
)
target_compile_definitions(test_halcyon_symbios_record_errors PRIVATE HAVE_CONFIG_H)
if(WIN32)
    target_compile_definitions(test_halcyon_symbios_record_errors PRIVATE _CRT_SECURE_NO_WARNINGS)
    target_link_libraries(test_halcyon_symbios_record_errors PRIVATE SetupAPI.lib ws2_32.lib)
endif()

# Issue #1801: the McLean Extreme tags the gas it breathed on the loop as
# the diluent (fork patch 0013). Builds a record by hand; also goes through
# the wrapper, the path download and re-parse share.
add_executable(test_mclean_extreme_diluent_usage
    test_mclean_extreme_diluent_usage.c
    ${WRAPPER_DIR}/libdc_wrapper.c
    ${WRAPPER_DIR}/libdc_download.c
    ${LIBDC_ALL_SOURCES}
)
target_include_directories(test_mclean_extreme_diluent_usage PRIVATE
    ${WRAPPER_DIR}
    ${LIBDC_DIR}/include
    ${LIBDC_DIR}/src
    ${PLATFORM_CONFIG_DIR}
)
target_compile_definitions(test_mclean_extreme_diluent_usage PRIVATE HAVE_CONFIG_H)
if(WIN32)
    target_compile_definitions(test_mclean_extreme_diluent_usage PRIVATE _CRT_SECURE_NO_WARNINGS)
    target_link_libraries(test_mclean_extreme_diluent_usage PRIVATE SetupAPI.lib ws2_32.lib)
endif()

# Regression test for issue #1223: a sample carrying two transmitter pressures
# must keep both. Goes through the wrapper, since the loss was in its per-sample
# accumulator rather than in libdivecomputer.
add_executable(test_multi_transmitter_pressure
    test_multi_transmitter_pressure.c
    ${WRAPPER_DIR}/libdc_wrapper.c
    ${WRAPPER_DIR}/libdc_download.c
    ${LIBDC_ALL_SOURCES}
)
target_include_directories(test_multi_transmitter_pressure PRIVATE
    ${WRAPPER_DIR}
    ${LIBDC_DIR}/include
    ${LIBDC_DIR}/src
    ${PLATFORM_CONFIG_DIR}
)
target_compile_definitions(test_multi_transmitter_pressure PRIVATE HAVE_CONFIG_H)
if(WIN32)
    target_compile_definitions(test_multi_transmitter_pressure PRIVATE _CRT_SECURE_NO_WARNINGS)
    target_link_libraries(test_multi_transmitter_pressure PRIVATE SetupAPI.lib ws2_32.lib)
endif()

# The transmitter serial libdivecomputer's Shearwater parser decodes from the
# opening records must reach the wrapper's tank summary, so the app can tell
# two computers paired to one transmitter apart from two cylinders.
add_executable(test_tank_transmitter_serial
    test_tank_transmitter_serial.c
    ${WRAPPER_DIR}/libdc_wrapper.c
    ${WRAPPER_DIR}/libdc_download.c
    ${LIBDC_ALL_SOURCES}
)
target_include_directories(test_tank_transmitter_serial PRIVATE
    ${WRAPPER_DIR}
    ${LIBDC_DIR}/include
    ${LIBDC_DIR}/src
    ${PLATFORM_CONFIG_DIR}
)
target_compile_definitions(test_tank_transmitter_serial PRIVATE HAVE_CONFIG_H)
if(WIN32)
    target_compile_definitions(test_tank_transmitter_serial PRIVATE _CRT_SECURE_NO_WARNINGS)
    target_link_libraries(test_tank_transmitter_serial PRIVATE SetupAPI.lib ws2_32.lib)
endif()

# Issue #4657: in Shearwater's Avelo mode the T1 transmitter's tank is the
# Avelo Hydrotank, tagged DC_USAGE_HYDROTANK so the app keeps its pressure out
# of gas consumption.
add_executable(test_shearwater_avelo_hydrotank
    test_shearwater_avelo_hydrotank.c
    ${WRAPPER_DIR}/libdc_wrapper.c
    ${WRAPPER_DIR}/libdc_download.c
    ${LIBDC_ALL_SOURCES}
)
target_include_directories(test_shearwater_avelo_hydrotank PRIVATE
    ${WRAPPER_DIR}
    ${LIBDC_DIR}/include
    ${LIBDC_DIR}/src
    ${PLATFORM_CONFIG_DIR}
)
target_compile_definitions(test_shearwater_avelo_hydrotank PRIVATE HAVE_CONFIG_H)
if(WIN32)
    target_compile_definitions(test_shearwater_avelo_hydrotank PRIVATE _CRT_SECURE_NO_WARNINGS)
    target_link_libraries(test_shearwater_avelo_hydrotank PRIVATE SetupAPI.lib ws2_32.lib)
endif()

# Regression test for issue #1481: since APOS5 firmware 5.2.11 the Ratio iX3M 2
# packs tank data into the high bits of the sample record type, and the parser
# skipped every record whose type was not literally 0, so dives imported as
# 0 m / 0 min. Goes through the wrapper so the whole parse path is covered.
add_executable(test_ratio_ix3m2_record_type
    test_ratio_ix3m2_record_type.c
    ${WRAPPER_DIR}/libdc_wrapper.c
    ${WRAPPER_DIR}/libdc_download.c
    ${LIBDC_ALL_SOURCES}
)
target_include_directories(test_ratio_ix3m2_record_type PRIVATE
    ${WRAPPER_DIR}
    ${LIBDC_DIR}/include
    ${LIBDC_DIR}/src
    ${PLATFORM_CONFIG_DIR}
)
target_compile_definitions(test_ratio_ix3m2_record_type PRIVATE HAVE_CONFIG_H)
if(WIN32)
    target_compile_definitions(test_ratio_ix3m2_record_type PRIVATE _CRT_SECURE_NO_WARNINGS)
    target_link_libraries(test_ratio_ix3m2_record_type PRIVATE SetupAPI.lib ws2_32.lib)
endif()

# Issue #5879: the Mares Icon HD family waits for its ACK one byte at a time.
# A port that keeps sending other bytes must not keep that wait going forever,
# must not log a warning per byte, and a cancel must end it. Drives the real
# mares_iconhd.c through the wrapper over a scripted serial iostream.
add_executable(test_mares_iconhd_ack_wait
    test_mares_iconhd_ack_wait.c
    ${WRAPPER_DIR}/libdc_wrapper.c
    ${WRAPPER_DIR}/libdc_download.c
    ${LIBDC_ALL_SOURCES}
)
target_include_directories(test_mares_iconhd_ack_wait PRIVATE
    ${WRAPPER_DIR}
    ${LIBDC_DIR}/include
    ${LIBDC_DIR}/src
    ${PLATFORM_CONFIG_DIR}
)
target_compile_definitions(test_mares_iconhd_ack_wait PRIVATE HAVE_CONFIG_H)
if(WIN32)
    target_compile_definitions(test_mares_iconhd_ack_wait PRIVATE _CRT_SECURE_NO_WARNINGS)
    target_link_libraries(test_mares_iconhd_ack_wait PRIVATE SetupAPI.lib ws2_32.lib)
endif()

# Issue #5294: the Mares Genius reports the gradient factors the dive ran on,
# the pair at header offset 0xC0 (fork patch 0019). Uses the first
# records of a reporter's dive; goes through the wrapper, as download and
# re-parse do.
add_executable(test_mares_genius_gf
    test_mares_genius_gf.c
    ${WRAPPER_DIR}/libdc_wrapper.c
    ${WRAPPER_DIR}/libdc_download.c
    ${LIBDC_ALL_SOURCES}
)
target_include_directories(test_mares_genius_gf PRIVATE
    ${WRAPPER_DIR}
    ${LIBDC_DIR}/include
    ${LIBDC_DIR}/src
    ${PLATFORM_CONFIG_DIR}
)
target_compile_definitions(test_mares_genius_gf PRIVATE HAVE_CONFIG_H)
if(WIN32)
    target_compile_definitions(test_mares_genius_gf PRIVATE _CRT_SECURE_NO_WARNINGS)
    target_link_libraries(test_mares_genius_gf PRIVATE SetupAPI.lib ws2_32.lib)
endif()

# Issue #5879: the Mares set-time command has no reply payload, so the clock
# sync after a download reads zero bytes into a NULL buffer. The bridge must
# not hand that NULL to a platform callback (the Darwin ones force-unwrap it).
add_executable(test_mares_iconhd_clock_sync
    test_mares_iconhd_clock_sync.c
    ${WRAPPER_DIR}/libdc_wrapper.c
    ${WRAPPER_DIR}/libdc_download.c
    ${LIBDC_ALL_SOURCES}
)
target_include_directories(test_mares_iconhd_clock_sync PRIVATE
    ${WRAPPER_DIR}
    ${LIBDC_DIR}/include
    ${LIBDC_DIR}/src
    ${PLATFORM_CONFIG_DIR}
)
target_compile_definitions(test_mares_iconhd_clock_sync PRIVATE HAVE_CONFIG_H)
if(WIN32)
    target_compile_definitions(test_mares_iconhd_clock_sync PRIVATE _CRT_SECURE_NO_WARNINGS)
    target_link_libraries(test_mares_iconhd_clock_sync PRIVATE SetupAPI.lib ws2_32.lib)
endif()

# Issue #5879: the bridge completes zero-length reads and writes itself. No
# driver writes zero bytes, so the test #includes libdc_download.c to call the
# static bridge functions directly (and does not link it a second time).
add_executable(test_bridge_zero_length_io
    test_bridge_zero_length_io.c
    ${WRAPPER_DIR}/libdc_wrapper.c
    ${LIBDC_ALL_SOURCES}
)
target_include_directories(test_bridge_zero_length_io PRIVATE
    ${WRAPPER_DIR}
    ${LIBDC_DIR}/include
    ${LIBDC_DIR}/src
    ${PLATFORM_CONFIG_DIR}
)
target_compile_definitions(test_bridge_zero_length_io PRIVATE HAVE_CONFIG_H)
if(WIN32)
    target_compile_definitions(test_bridge_zero_length_io PRIVATE _CRT_SECURE_NO_WARNINGS)
    target_link_libraries(test_bridge_zero_length_io PRIVATE SetupAPI.lib ws2_32.lib)
endif()

# Issue #5294: the one line per download that says where its time went. Also
# #includes libdc_download.c, for the static bridge functions it measures.
add_executable(test_transfer_stats
    test_transfer_stats.c
    ${WRAPPER_DIR}/libdc_wrapper.c
    ${LIBDC_ALL_SOURCES}
)
target_include_directories(test_transfer_stats PRIVATE
    ${WRAPPER_DIR}
    ${LIBDC_DIR}/include
    ${LIBDC_DIR}/src
    ${PLATFORM_CONFIG_DIR}
)
target_compile_definitions(test_transfer_stats PRIVATE HAVE_CONFIG_H)
if(WIN32)
    target_compile_definitions(test_transfer_stats PRIVATE _CRT_SECURE_NO_WARNINGS)
    target_link_libraries(test_transfer_stats PRIVATE SetupAPI.lib ws2_32.lib)
endif()

# PR #342: the Cressi Leonardo logs a deco obligation in bit 11 of each sample
# word and grades its ascent rate 0-3, of which only level 3 sounds the alarm.
# Goes through the wrapper, because what the parser may leave unreported
# depends on the wrapper carrying deco state forward across samples.
add_executable(test_cressi_leonardo_deco
    test_cressi_leonardo_deco.c
    ${WRAPPER_DIR}/libdc_wrapper.c
    ${WRAPPER_DIR}/libdc_download.c
    ${LIBDC_ALL_SOURCES}
)
target_include_directories(test_cressi_leonardo_deco PRIVATE
    ${WRAPPER_DIR}
    ${LIBDC_DIR}/include
    ${LIBDC_DIR}/src
    ${PLATFORM_CONFIG_DIR}
)
target_compile_definitions(test_cressi_leonardo_deco PRIVATE HAVE_CONFIG_H)
if(WIN32)
    target_compile_definitions(test_cressi_leonardo_deco PRIVATE _CRT_SECURE_NO_WARNINGS)
    target_link_libraries(test_cressi_leonardo_deco PRIVATE SetupAPI.lib ws2_32.lib)
endif()

enable_testing()
# Issue #4094: how the Windows BLE transport classifies a failed connect.
# The classifier is plain C++ with no WinRT, so it builds on any host;
# windows/ble_io_stream.cc pins its GATT status values against the real enum.
add_executable(test_ble_connect_failure
    test_ble_connect_failure.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/../../windows/ble_connect_failure.cc
)
target_include_directories(test_ble_connect_failure PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR}/../../windows
)
set_target_properties(test_ble_connect_failure PROPERTIES
    CXX_STANDARD 17
    CXX_STANDARD_REQUIRED ON
)

# Issue #4094: when the Windows Bluetooth download retries LE discovery, and
# when it takes the Classic RFCOMM route for a dual-mode computer.
add_executable(test_bluetooth_route_policy
    test_bluetooth_route_policy.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/../../windows/bluetooth_route_policy.cc
)
target_include_directories(test_bluetooth_route_policy PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR}/../../windows
    ${WRAPPER_DIR}
)
set_target_properties(test_bluetooth_route_policy PROPERTIES
    CXX_STANDARD 17
    CXX_STANDARD_REQUIRED ON
)

# Issue #4575: the Linux BLE transport waits for BlueZ to resolve the GATT
# services before enumerating them. The wait loop is plain C with no GLib, so
# it builds on any host; linux/ble_io_stream.c supplies the D-Bus probes.
add_executable(test_ble_services_wait
    test_ble_services_wait.c
    ${CMAKE_CURRENT_SOURCE_DIR}/../../linux/ble_services_wait.c
)
target_include_directories(test_ble_services_wait PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR}/../../linux
)

add_test(NAME test_dive_converter COMMAND test_dive_converter)
add_test(NAME test_serial_callbacks COMMAND test_serial_callbacks)
add_test(NAME test_descriptor_matcher COMMAND test_descriptor_matcher)
add_test(NAME test_descriptor_match_integration COMMAND test_descriptor_match_integration)
add_test(NAME test_usbhid_descriptor_match COMMAND test_usbhid_descriptor_match)
add_test(NAME test_descriptor_iterator_transports COMMAND test_descriptor_iterator_transports)
add_test(NAME test_descriptor_delivery_order COMMAND test_descriptor_delivery_order)
add_test(NAME test_ble_characteristic_read COMMAND test_ble_characteristic_read)
add_test(NAME test_reported_product COMMAND test_reported_product)
add_test(NAME test_hw_ostc3_read COMMAND test_hw_ostc3_read)
add_test(NAME test_shearwater_petrel_foreach COMMAND test_shearwater_petrel_foreach)
add_test(NAME test_shearwater_common_download COMMAND test_shearwater_common_download)
add_test(NAME test_uwatec_smart_ble_download COMMAND test_uwatec_smart_ble_download)
add_test(NAME test_event_type_names COMMAND test_event_type_names)
add_test(NAME test_download_clock_sync COMMAND test_download_clock_sync)
add_test(NAME test_download_cutoff COMMAND test_download_cutoff)
add_test(NAME test_download_log_lines COMMAND test_download_log_lines)
add_test(NAME test_cressi_goa_ble_download COMMAND test_cressi_goa_ble_download)
add_test(NAME test_halcyon_symbios_ble_download COMMAND test_halcyon_symbios_ble_download)
add_test(NAME test_parse_raw_dive COMMAND test_parse_raw_dive
    WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
)
add_test(NAME test_multi_transmitter_pressure COMMAND test_multi_transmitter_pressure
    WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
)
add_test(NAME test_shearwater_o2_millivolt COMMAND test_shearwater_o2_millivolt
    WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
)
add_test(NAME test_tank_transmitter_serial COMMAND test_tank_transmitter_serial
    WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
)
add_test(NAME test_shearwater_avelo_hydrotank COMMAND test_shearwater_avelo_hydrotank
    WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
)
add_test(NAME test_shearwater_avelo_samples COMMAND test_shearwater_avelo_samples
    WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
)
add_test(NAME test_halcyon_symbios_trim COMMAND test_halcyon_symbios_trim)
add_test(NAME test_halcyon_symbios_gas_config COMMAND test_halcyon_symbios_gas_config)
add_test(NAME test_halcyon_symbios_record_errors COMMAND test_halcyon_symbios_record_errors)
add_test(NAME test_mclean_extreme_diluent_usage COMMAND test_mclean_extreme_diluent_usage)
add_test(NAME test_ratio_ix3m2_record_type COMMAND test_ratio_ix3m2_record_type)
add_test(NAME test_cressi_leonardo_deco COMMAND test_cressi_leonardo_deco)
add_test(NAME test_ble_connect_failure COMMAND test_ble_connect_failure)
add_test(NAME test_bluetooth_route_policy COMMAND test_bluetooth_route_policy)
add_test(NAME test_ble_services_wait COMMAND test_ble_services_wait)
add_test(NAME test_mares_iconhd_ack_wait COMMAND test_mares_iconhd_ack_wait)
add_test(NAME test_mares_iconhd_clock_sync COMMAND test_mares_iconhd_clock_sync)
add_test(NAME test_mares_genius_gf COMMAND test_mares_genius_gf)
add_test(NAME test_bridge_zero_length_io COMMAND test_bridge_zero_length_io)
add_test(NAME test_transfer_stats COMMAND test_transfer_stats)
