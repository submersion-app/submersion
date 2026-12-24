#!/bin/bash
#
# Gives a running MinIO container a key that can list and read one bucket
# and nothing else, as a view-only browser needs (issue #4165). The browser
# suite and the web smoke use it to prove such a browser writes nothing.
#
# MinIO's own `readonly` policy does not list a bucket, so the policy is
# spelled out; the user guide (docs/user/web-app.md) shows the same one.
#
# Usage: create_read_only_key.sh <container> <bucket> <access key> <secret key>
#
# MINIO_ROOT_USER and MINIO_ROOT_PASSWORD name the store's own key.

set -euo pipefail

if [ "$#" -ne 4 ]; then
  echo "usage: create_read_only_key.sh <container> <bucket> <access key> <secret key>" >&2
  exit 2
fi
CONTAINER="$1"
BUCKET="$2"
ACCESS_KEY="$3"
SECRET_KEY="$4"

POLICY="$(mktemp)"
trap 'rm -f "$POLICY"' EXIT
cat > "$POLICY" <<JSON
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": ["s3:GetBucketLocation", "s3:ListBucket"],
      "Resource": ["arn:aws:s3:::$BUCKET"]
    },
    {
      "Effect": "Allow",
      "Action": ["s3:GetObject"],
      "Resource": ["arn:aws:s3:::$BUCKET/*"]
    }
  ]
}
JSON
# mktemp makes the file readable by its owner alone, who may not be the user
# the container runs as.
chmod 644 "$POLICY"

docker cp "$POLICY" "$CONTAINER:/tmp/view-only.json"
docker exec "$CONTAINER" mc alias set local http://localhost:9000 \
  "$MINIO_ROOT_USER" "$MINIO_ROOT_PASSWORD"
docker exec "$CONTAINER" mc admin policy create local view-only \
  /tmp/view-only.json
docker exec "$CONTAINER" mc admin user add local "$ACCESS_KEY" "$SECRET_KEY"
docker exec "$CONTAINER" mc admin policy attach local view-only \
  --user "$ACCESS_KEY"
