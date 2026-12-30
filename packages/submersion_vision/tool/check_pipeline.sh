#!/bin/sh
# Builds and runs pipeline_check.swift against this package's
# VisionPipeline.swift, DecodeLanes.swift and PhotoAhead.swift: a model's
# output must be read right and quickly whatever its memory layout, a video's
# frames decoded side by side must each be used once and stop together, and a
# photo prepared ahead must be the one asked for or none. Needs no model and
# no Flutter, so it runs wherever swiftc does.
#
#   packages/submersion_vision/tool/check_pipeline.sh [OUT_DIR]
set -eu
here=$(cd "$(dirname "$0")" && pwd)
out=${1:-${TMPDIR:-/tmp}/species_pipeline_check}
mkdir -p "$out"
swiftc -O -parse-as-library -o "$out/pipeline_check" \
  "$here/pipeline_check.swift" \
  "$here/../darwin/Classes/DecodeLanes.swift" \
  "$here/../darwin/Classes/PhotoAhead.swift" \
  "$here/../darwin/Classes/VisionPipeline.swift"
"$out/pipeline_check"
