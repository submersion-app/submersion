#!/usr/bin/env bash
# Builds the web app's container image from a bundle folder, starts it,
# checks what it serves, and with --push publishes it (issue #4164).
#
#   build_web_image.sh BUNDLE_DIR
#   build_web_image.sh BUNDLE_DIR --push IMAGE --version VERSION TAG...
#
# BUNDLE_DIR is build/web, or an unpacked Submersion-<tag>-Web.zip; the
# Dockerfile inside it is used as it is. IMAGE is a ghcr.io name, and docker
# must already be signed in to push to it.
#
# ci.yaml runs the first form on every code pull request, and
# publish-web-image.yml the second for a stable release. Both build the same
# two machine types, so a release never meets a build CI has not tried.
#
# Exits 0 when the image is good (and pushed), 1 when it is not, 2 when the
# call is wrong. A package nobody can pull yet is a warning: a new one starts
# private, and only its owner can change that.
set -euo pipefail

DOCKER=${WEB_IMAGE_DOCKER:-docker}
CURL=${WEB_IMAGE_CURL:-curl}
SLEEP=${WEB_IMAGE_SLEEP:-sleep}

PLATFORMS=linux/amd64,linux/arm64
BASE_IMAGE=nginx:alpine
CHECK_TAG=submersion-web:check
SOURCE_URL=https://github.com/submersion-app/submersion
SETUP_DOC=docs/developer/web-site-setup.md

# Mirrors of the Docker Official Images, tried in order. Docker Hub limits
# anonymous pulls per IP and GitHub's runners share IPs, so it comes last
# (issues #3139 and #3424; the package checks in ci.yaml do the same).
BASE_REGISTRIES=(
  public.ecr.aws/docker/library
  mirror.gcr.io/library
  docker.io/library
)
# Building for two machine types needs BuildKit in a container of its own,
# whose image also lives on Docker Hub.
BUILDER_REGISTRIES=(mirror.gcr.io docker.io)

usage() {
  echo "::error::$1" >&2
  echo "usage: build_web_image.sh BUNDLE_DIR [--push IMAGE --version VERSION TAG...]" >&2
  exit 2
}

error() { echo "::error::$1" >&2; }

BUNDLE=${1:-}
[ -n "$BUNDLE" ] || usage "no bundle folder given"
shift
[ -f "$BUNDLE/Dockerfile" ] || usage "$BUNDLE has no Dockerfile; it is not a web bundle"

IMAGE=
VERSION=
TAGS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --push) IMAGE=${2:-}; [ -n "$IMAGE" ] || usage "--push needs an image name"; shift 2 ;;
    --version) VERSION=${2:-}; [ -n "$VERSION" ] || usage "--version needs a value"; shift 2 ;;
    -*) usage "unknown option $1" ;;
    *) TAGS+=("$1"); shift ;;
  esac
done
if [ -n "$IMAGE" ]; then
  [[ "$IMAGE" == ghcr.io/*/* ]] || usage "$IMAGE is not a ghcr.io image name"
  [ -n "$VERSION" ] || usage "--push needs --version"
  [ "${#TAGS[@]}" -gt 0 ] || usage "--push needs at least one tag"
elif [ -n "$VERSION" ] || [ "${#TAGS[@]}" -gt 0 ]; then
  usage "--version and tags only go with --push"
fi

BUILDER="submersion-web-$$"
CONTAINER=
TMP=$(mktemp -d)
cleanup() {
  [ -z "$CONTAINER" ] || "$DOCKER" rm -f "$CONTAINER" >/dev/null 2>&1 || true
  "$DOCKER" buildx rm "$BUILDER" >/dev/null 2>&1 || true
  rm -rf "$TMP"
}
trap cleanup EXIT

# base_from REGISTRY: prints its reference to the base image, pinned to the
# digest so the image checked and the image pushed are built on the same nginx.
base_from() {
  local attempt digest
  for attempt in 1 2 3; do
    if digest=$("$DOCKER" buildx imagetools inspect "$1/$BASE_IMAGE" \
      --format '{{.Manifest.Digest}}') && [[ "$digest" =~ ^sha256:[0-9a-f]{64}$ ]]; then
      echo "$1/$BASE_IMAGE@$digest"
      return 0
    fi
    echo "$1 did not answer for $BASE_IMAGE (attempt $attempt)" >&2
    [ "$attempt" -eq 3 ] || "$SLEEP" $((10 * attempt))
  done
  return 1
}

# build BASE ARG...: builds the bundle on that base image.
build() {
  local base=$1
  shift
  "$DOCKER" buildx build --builder "$BUILDER" \
    --build-context "$BASE_IMAGE=docker-image://$base" "$@" "$BUNDLE"
}

# Builds the release image for every platform and sets BASE to the base image
# used. The build is what falls back, not only the lookup: ECR Public answers
# for an image and then refuses its layers once an address is over its data
# cap (issue #3424). Exported rather than only built, so the index and its
# annotations are put together as they are for a push; the builder keeps the
# layers, so the later builds read nothing more from the registry.
build_all_platforms() {
  local registry
  for registry in "${BASE_REGISTRIES[@]}"; do
    BASE=$(base_from "$registry") || continue
    echo "Building on $BASE"
    if build "$BASE" "${RELEASE[@]}" --output "type=oci,dest=$TMP/image.tar"; then
      return 0
    fi
    echo "the build on $registry's $BASE_IMAGE failed" >&2
  done
  return 1
}

create_builder() {
  local registry
  for registry in "${BUILDER_REGISTRIES[@]}"; do
    if "$DOCKER" buildx create --name "$BUILDER" --driver docker-container \
      --driver-opt "image=$registry/moby/buildkit:buildx-stable-1" --bootstrap; then
      return 0
    fi
    echo "no builder from $registry" >&2
    # A builder that failed to start still holds its name.
    "$DOCKER" buildx rm "$BUILDER" >/dev/null 2>&1 || true
  done
  return 1
}

# fetch PATH NAME: saves the body and headers as NAME.body and NAME.headers.
fetch() {
  "$CURL" -sS --fail --max-time 10 -o "$TMP/$2.body" -D "$TMP/$2.headers" "$BASE_URL$1"
}

# expect_header NAME HEADER VALUE
expect_header() {
  if ! grep -qixF "$2: $3" < <(tr -d '\r' < "$TMP/$1.headers"); then
    error "The image serves $1 without '$2: $3'."
    return 1
  fi
}

check_image() {
  local ready="" name
  for _ in $(seq 30); do
    if fetch / page 2>"$TMP/curl.err"; then
      ready=1
      break
    fi
    "$SLEEP" 1
  done
  if [ -z "$ready" ]; then
    error "The image never served its page: $(cat "$TMP/curl.err")"
    return 1
  fi
  fetch /sqlite3.wasm wasm || { error "The image does not serve sqlite3.wasm."; return 1; }
  # nginx.conf sends every path it has no file for to the app.
  fetch /no/such/page fallback || { error "The image does not serve the app at an unknown path."; return 1; }
  for name in page wasm; do
    expect_header "$name" Cross-Origin-Opener-Policy same-origin || return 1
    expect_header "$name" Cross-Origin-Embedder-Policy credentialless || return 1
  done
  expect_header wasm Content-Type application/wasm || return 1
  for name in page fallback; do
    # `page` is the front page, `fallback` an unknown path.
    if ! cmp -s "$TMP/$name.body" "$BUNDLE/index.html"; then
      error "The image's $name page is not the bundle's index.html."
      return 1
    fi
  done
}

# GitHub's package page reads these: from the index for an image of several
# machine types, from the labels in each one.
RELEASE=(--platform "$PLATFORMS" --provenance=false)
for entry in "source=$SOURCE_URL" "version=${VERSION:-check}" \
  "description=The Submersion dive logging application for your own web server"; do
  RELEASE+=(
    --label "org.opencontainers.image.$entry"
    --annotation "index:org.opencontainers.image.$entry"
  )
done

create_builder || { error "Could not start a builder."; exit 1; }
BASE=
build_all_platforms || { error "The image could not be built from any registry's $BASE_IMAGE."; exit 1; }

build "$BASE" --load -t "$CHECK_TAG"
CONTAINER=$("$DOCKER" run -d -p 127.0.0.1::80 "$CHECK_TAG")
BASE_URL="http://$("$DOCKER" port "$CONTAINER" 80/tcp | head -n 1)"
if ! check_image; then
  "$DOCKER" logs "$CONTAINER" 2>&1 || true
  exit 1
fi
echo "The image serves the app as it should."

if [ -z "$IMAGE" ]; then
  echo "Built for $PLATFORMS; nothing was pushed."
  exit 0
fi

for tag in "${TAGS[@]}"; do
  RELEASE+=(-t "$IMAGE:$tag")
done
build "$BASE" "${RELEASE[@]}" --push
echo "Pushed $IMAGE: ${TAGS[*]}"

# GitHub hands out an anonymous pull token only for a public package.
status=$("$CURL" -sS --max-time 20 -o /dev/null -w '%{http_code}' \
  "https://ghcr.io/token?scope=repository:${IMAGE#ghcr.io/}:pull") || status="no answer"
if [ "$status" != 200 ]; then
  echo "::warning::$IMAGE cannot be pulled without signing in ($status). If the package is still private, make it public: $SETUP_DOC"
fi
