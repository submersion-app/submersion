# Invalid and Uncertain Dive Recordings

Design document, 2026-12-31.

Issue: [#2020](https://github.com/submersion-app/submersion/issues/2020)

## Problem

A dive computer may contain a bench pressure test, a dry hyperbaric-chamber
session, or a real dive whose pressure sensor failed. These records must remain
in the logbook, but they do not all have the same meaning for exposure
analysis.

## Decisions

| Recording validity | Meaning | Exposure carry-forward |
| --- | --- | --- |
| `valid` | Ordinary recording | Included |
| `nonExposure` | Demonstrably synthetic/non-diver pressure record | Excluded from descriptive statistics and exposure carry-forward |
| `uncertainExposure` | A diver may have experienced the exposure, but the recording is corrupt or incomplete | Kept visible and not converted to a safe zero |

The `nonExposure` choice is intentionally narrow. A dry dive or chamber dive
is an actual pressure exposure and must not be classified as non-exposure just
because it is unusual or was not in open water. When the facts do not establish
absence of exposure, the user must choose `uncertainExposure` and downstream
analysis must surface that uncertainty rather than implying a medical or
safety conclusion.

The value is separate from the existing descriptive-statistics flags. Those
flags answer whether a diver wants a record in aggregates; this field answers
what the recording can safely establish about exposure. It is persisted,
editable, synchronized, included in agent documents, and round-tripped through
UDDF's app-specific metadata.

## Current implementation boundary

Schema v847 stores the validity and the shared statistics scope excludes only
`nonExposure`. Existing rows default to `valid`. The remaining analysis
consumers must preserve `uncertainExposure` as an explicit unknown when they
cannot obtain a valid alternate source; no consumer may replace it with zero
tissue, CNS, OTU, or decompression exposure.
