#!/bin/bash
#
# Starts a throwaway Gitea or Forgejo server with one private, empty
# repository at check/logs, and prints a token that can push to it (issue
# #4163). The Git host check and the browser suite use it.
#
# Usage: start_git_host.sh <container> <port> <image> [allowed origin]
#
# With an allowed origin the server answers that site, by the rule the web
# app tells the diver to add; without one it refuses every other site, as an
# untouched server does.

set -euo pipefail

if [ "$#" -lt 3 ] || [ "$#" -gt 4 ]; then
  echo "usage: start_git_host.sh <container> <port> <image> [allowed origin]" >&2
  exit 2
fi
NAME="$1"
URL="http://localhost:$2"
IMAGE="$3"

cors=()
if [ -n "${4:-}" ]; then
  cors=(
    -e GITEA__cors__ENABLED=true
    -e "GITEA__cors__ALLOW_DOMAIN=$4"
    -e 'GITEA__cors__HEADERS=Content-Type,User-Agent,Authorization'
  )
fi

for attempt in 1 2 3; do
  if docker pull --quiet "$IMAGE" >&2; then break; fi
  if [ "$attempt" -eq 3 ]; then
    echo "::error::could not pull $IMAGE" >&2
    exit 1
  fi
  sleep $((attempt * 10))
done

docker run -d --pull=never --name "$NAME" -p "$2:3000" \
  -e GITEA__security__INSTALL_LOCK=true \
  ${cors[@]+"${cors[@]}"} "$IMAGE" >&2

up=0
for _ in $(seq 1 60); do
  if curl -sf -o /dev/null "$URL/api/v1/version"; then up=1; break; fi
  sleep 2
done
if [ "$up" -eq 0 ]; then
  echo "::error::$NAME did not come up" >&2
  docker logs "$NAME" >&2
  exit 1
fi

docker exec -u git "$NAME" gitea admin user create \
  --username check --email check@example.invalid \
  --random-password --must-change-password=false > /dev/null
token="$(docker exec -u git "$NAME" gitea admin user \
  generate-access-token --username check --token-name check \
  --scopes write:repository,write:user --raw | tail -n 1)"
curl -sf -o /dev/null -X POST "$URL/api/v1/user/repos" \
  -H "Authorization: token $token" -H 'Content-Type: application/json' \
  -d '{"name": "logs", "private": true}'
echo "$token"
