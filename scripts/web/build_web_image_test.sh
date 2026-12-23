#!/usr/bin/env bash
# Tests for build_web_image.sh, which builds the web app's container image,
# starts it, checks what it serves and only then pushes it (issue #4164).
#
# The property that matters: an image that serves a broken page is never
# pushed. The push itself first runs on a real release, so everything that
# decides whether and what to push is driven here.
#
# docker is a stub that records its calls. The "container" it starts is a
# small local web server standing in for nginx, and the checks read it with
# the real curl; only the registry's token address is answered by a stub. So
# this suite needs no Docker and never leaves the machine.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD="$SCRIPT_DIR/build_web_image.sh"
IMAGE=ghcr.io/submersion-app/submersion-web
DIGEST="sha256:$(printf 'a%.0s' {1..64})"

fail() {
  echo "FAIL: $1"
  echo "--- output"; echo "${OUT:-}"
  echo "--- docker calls"; cat "$WORK/calls" 2>/dev/null || true
  exit 1
}

WORK=$(mktemp -d)
# The stubs find their settings and record files through these.
export WORK DIGEST
SERVER_PID=
cleanup() {
  if [ -n "$SERVER_PID" ]; then
    kill "$SERVER_PID" 2>/dev/null || true
    wait "$SERVER_PID" 2>/dev/null || true
  fi
  rm -rf "$WORK"
}
trap cleanup EXIT

mkdir "$WORK/bundle"
echo '<html>the app</html>' > "$WORK/bundle/index.html"
echo 'wasm' > "$WORK/bundle/sqlite3.wasm"
echo 'FROM nginx:alpine' > "$WORK/bundle/Dockerfile"

# Answers as nginx.conf does, except for the fault named in $WORK/fault.
cat > "$WORK/server.py" <<'PY'
import http.server, os
work = os.environ["WORK"]
def read(name):
    with open(os.path.join(work, name), "rb") as f:
        return f.read()
class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        fault = read("fault").decode().strip()
        wasm = self.path.endswith(".wasm")
        app = self.path in ("/", "/index.html")
        body = read("bundle/sqlite3.wasm" if wasm else "bundle/index.html")
        if fault == "wrong-fallback" and not wasm and not app:
            body = b"404 page"
        kind = "application/wasm" if wasm else "text/html"
        if fault == "wrong-wasm-type" and wasm:
            kind = "application/octet-stream"
        self.send_response(500 if fault == "server-error" else 200)
        self.send_header("Content-Type", kind)
        if not (fault == "no-opener-header" and app):
            self.send_header("Cross-Origin-Opener-Policy", "same-origin")
        if not (fault == "no-embedder-header-on-wasm" and wasm):
            self.send_header("Cross-Origin-Embedder-Policy", "credentialless")
        self.end_headers()
        self.wfile.write(body)
    def log_message(self, *args):
        pass
server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
with open(os.path.join(work, "port.tmp"), "w") as f:
    f.write(str(server.server_address[1]))
os.rename(os.path.join(work, "port.tmp"), os.path.join(work, "port"))
server.serve_forever()
PY
: > "$WORK/fault"
python3 "$WORK/server.py" &
SERVER_PID=$!
for _ in $(seq 100); do [ -f "$WORK/port" ] && break; sleep 0.1; done
[ -f "$WORK/port" ] || { echo "FAIL: the test server did not start"; exit 1; }

# $WORK/down lists words; a call naming one of them fails, as a registry that
# is down or over its limit does. $WORK/no-layers lists registries that
# answer for the image but refuse its layers.
cat > "$WORK/docker" <<'STUB'
#!/usr/bin/env bash
echo "$*" >> "$WORK/calls"
case "$1 $2" in
  "buildx imagetools"|"buildx create")
    while read -r word; do
      case "$*" in *"$word"*) echo "toomanyrequests" >&2; exit 1 ;; esac
    done < "$WORK/down"
    [ "$2" = create ] || echo "$DIGEST"
    ;;
  "buildx build")
    while read -r word; do
      case "$*" in *"docker-image://$word"*) echo "toomanyrequests" >&2; exit 1 ;; esac
    done < "$WORK/no-layers"
    case "$*" in *--push*) [ ! -f "$WORK/push-fails" ] || exit 1 ;; esac
    ;;
  "run "*) echo container-1 ;;
  "port "*) echo "127.0.0.1:$(cat "$WORK/port")" ;;
  "logs "*) echo "nginx says hello" ;;
esac
STUB
cat > "$WORK/curl" <<'STUB'
#!/usr/bin/env bash
case "$*" in
  *https://ghcr.io/token*) echo "$*" >> "$WORK/token-calls"; printf '%s' "$(cat "$WORK/token-status")" ;;
  *https://*) echo "the test must not reach the network: $*" >&2; exit 99 ;;
  *) exec curl "$@" ;;
esac
STUB
cat > "$WORK/sleep" <<'STUB'
#!/usr/bin/env bash
STUB
chmod +x "$WORK/docker" "$WORK/curl" "$WORK/sleep"

# run ARG...: runs the script, leaving its exit code in STATUS and its
# combined output in OUT. FAULT, DOWN, NO_LAYERS, TOKEN_STATUS and
# PUSH_FAILS set the stubs up for one run.
run() {
  : > "$WORK/calls"
  : > "$WORK/token-calls"
  echo "${FAULT:-}" > "$WORK/fault"
  printf '%s' "${DOWN:+$DOWN$'\n'}" > "$WORK/down"
  printf '%s' "${NO_LAYERS:+$NO_LAYERS$'\n'}" > "$WORK/no-layers"
  echo "${TOKEN_STATUS:-200}" > "$WORK/token-status"
  rm -f "$WORK/push-fails"
  [ -z "${PUSH_FAILS:-}" ] || touch "$WORK/push-fails"
  STATUS=0
  OUT=$(WEB_IMAGE_DOCKER="$WORK/docker" WEB_IMAGE_CURL="$WORK/curl" \
    WEB_IMAGE_SLEEP="$WORK/sleep" "$BUILD" "$@" 2>&1) || STATUS=$?
}
PUSH_ARGS=("$WORK/bundle" --push "$IMAGE" --version 1.8.9.10100 1.8.9.10100 1.8.9 latest)

called() { grep -q -- "$1" "$WORK/calls"; }
expect_status() { [ "$STATUS" -eq "$1" ] || fail "$2: expected exit $1, got $STATUS"; }
expect_cleaned() {
  called '^rm -f container-1$' || fail "$1: the container was left running"
  called '^buildx rm ' || fail "$1: the builder was left behind"
}

# --- Without --push: both machine types build, and nothing is pushed.
run "$WORK/bundle"
expect_status 0 "check only"
called '^buildx build .*--platform linux/amd64,linux/arm64' || fail "check only: both machine types are not built"
called '--push' && fail "check only: something was pushed"
[ -s "$WORK/token-calls" ] && fail "check only: asked the registry about a push that did not happen"
expect_cleaned "check only"
echo "ok: checks without pushing"

# --- With --push: one push of both machine types under every tag, after the
# image was started and checked.
run "${PUSH_ARGS[@]}"
expect_status 0 "push"
[ "$(grep -c -- '--push' "$WORK/calls")" -eq 1 ] || fail "push: expected exactly one push"
push=$(grep -- '--push' "$WORK/calls")
for want in "--platform linux/amd64,linux/arm64" "-t $IMAGE:1.8.9.10100" \
  "-t $IMAGE:1.8.9" "-t $IMAGE:latest" \
  "org.opencontainers.image.version=1.8.9.10100" \
  "org.opencontainers.image.source=https://github.com/submersion-app/submersion" \
  "nginx:alpine=docker-image://public.ecr.aws/docker/library/nginx:alpine@$DIGEST"; do
  # The space keeps 1.8.9 from matching inside 1.8.9.10100.
  [[ "$push " == *"$want "* ]] || fail "push: missing '$want'"
done
ran=$(grep -n '^run ' "$WORK/calls" | cut -d: -f1)
pushed=$(grep -n -- '--push' "$WORK/calls" | cut -d: -f1)
[ "$ran" -lt "$pushed" ] || fail "push: pushed before the image was started"
[[ "$OUT" != *"::warning::"* ]] || fail "push: warned about a public package"
expect_cleaned "push"
echo "ok: pushes every tag once, after the checks"

# --- A fault in what the image serves stops the push.
for fault in server-error no-opener-header no-embedder-header-on-wasm wrong-wasm-type wrong-fallback; do
  FAULT=$fault run "${PUSH_ARGS[@]}"
  expect_status 1 "$fault"
  called '--push' && fail "$fault: a broken image was pushed"
  [[ "$OUT" == *"::error::"* ]] || fail "$fault: no error annotation"
  [[ "$OUT" == *"nginx says hello"* ]] || fail "$fault: the container's log is missing"
  expect_cleaned "$fault"
done
echo "ok: a broken image is never pushed"

# --- A registry that keeps failing gives way to the next.
DOWN=public.ecr.aws run "${PUSH_ARGS[@]}"
expect_status 0 "first registry down"
[ "$(grep -c 'imagetools inspect public.ecr.aws' "$WORK/calls")" -eq 3 ] || fail "first registry down: expected three tries"
grep -q -- "docker-image://mirror.gcr.io/library/nginx:alpine@$DIGEST .*--push" "$WORK/calls" \
  || fail "first registry down: the next one was not used"
# Answering for the image is not serving it: ECR Public caps the data an
# anonymous client pulls (issue #3424), which only shows when layers are read.
NO_LAYERS=public.ecr.aws run "${PUSH_ARGS[@]}"
expect_status 0 "first registry refuses layers"
grep -q -- "docker-image://mirror.gcr.io/library/nginx:alpine@$DIGEST .*--push" "$WORK/calls" \
  || fail "first registry refuses layers: the next one was not used"
NO_LAYERS=$'public.ecr.aws\nmirror.gcr.io\ndocker.io' run "${PUSH_ARGS[@]}"
expect_status 1 "every registry refuses layers"
called '--push' && fail "every registry refuses layers: something was pushed"
DOWN=nginx:alpine run "${PUSH_ARGS[@]}"
expect_status 1 "every registry down"
called '^buildx build' && fail "every registry down: built without a base image"
DOWN=mirror.gcr.io/moby run "${PUSH_ARGS[@]}"
expect_status 0 "builder mirror down"
called '^buildx create .*image=docker.io/moby/buildkit' || fail "builder mirror down: Docker Hub was not tried"
echo "ok: falls back between registries"

# --- A package that is still private is a warning, not a failed release.
TOKEN_STATUS=403 run "${PUSH_ARGS[@]}"
expect_status 0 "private package"
[[ "$OUT" == *"::warning::"*"docs/developer/web-site-setup.md"* ]] || fail "private package: no warning naming the setup page"
grep -q 'scope=repository:submersion-app/submersion-web:pull' "$WORK/token-calls" || fail "private package: asked about another package"
echo "ok: warns about a private package"

# --- A failed push fails the run and still cleans up.
PUSH_FAILS=1 run "${PUSH_ARGS[@]}"
[ "$STATUS" -ne 0 ] || fail "failed push: reported success"
expect_cleaned "failed push"
echo "ok: a failed push fails the run"

# --- Mistakes in the call are refused before Docker is touched.
mkdir "$WORK/empty"
refused() {
  local name=$1
  shift
  run "$@"
  expect_status 2 "$name"
  [ ! -s "$WORK/calls" ] || fail "$name: called docker anyway"
}
refused "no folder"
refused "a folder without a Dockerfile" "$WORK/empty"
refused "a push without tags" "$WORK/bundle" --push "$IMAGE" --version 1.8.9.10100
refused "a push without a version" "$WORK/bundle" --push "$IMAGE" 1.8.9.10100
refused "another registry" "$WORK/bundle" --push docker.io/someone/web --version 1 1
echo "ok: refuses a wrong call"

echo "All build_web_image.sh tests passed"
