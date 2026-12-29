#!/usr/bin/env bash
# Tests the ingest CronJob's script against a throwaway MinIO server.
# Usage: test_ingest.sh <script taken from ingest-cronjob.yaml>
# Needs mc on PATH, and MINIO_URL, MINIO_ROOT_USER and MINIO_ROOT_PASSWORD set.
set -euo pipefail

script=$1
export LANDING BUCKET=ingest-test
LANDING=$(mktemp -d)

fail() { echo "FAIL: $*" >&2; exit 1; }
photo() { mkdir -p "$(dirname "$LANDING/$1")"; echo "photo $1" > "$LANDING/$1"; touch -d '5 minutes ago' "$LANDING/$1"; }
objects() { mc ls --recursive "t/$BUCKET" | wc -l; }
ingest() { bash "$script"; }

mc alias set t "$MINIO_URL" "$MINIO_ROOT_USER" "$MINIO_ROOT_PASSWORD" >/dev/null
mc mb "t/$BUCKET" >/dev/null

ingest || fail "an empty landing zone should succeed"

photo 2026/01/02/030405.jpg
photo 2026/01/02/031905.jpg
photo 2026/01/02/@eaDir/030405.jpg
ingest || fail "ingest failed"
[[ $(objects) == 2 ]] || fail "expected 2 objects, got $(objects)"
[[ $(mc cat "t/$BUCKET/2026/01/02/030405.jpg") == "photo 2026/01/02/030405.jpg" ]] || fail "content differs"
[[ ! -e $LANDING/2026/01/02/030405.jpg && ! -e $LANDING/2026/01/02/031905.jpg ]] || fail "ingested files were not removed"
echo "ok: photos move to the bucket, thumbnails are ignored"

rm -r "$LANDING/2026"
ingest || fail "ingest failed after the landing zone was cleared"
[[ $(objects) == 2 ]] || fail "clearing the landing zone changed the bucket"
echo "ok: clearing the landing zone leaves the bucket alone"

photo 2026/01/03/000000.jpg
touch "$LANDING/2026/01/03/000000.jpg"
ingest || fail "ingest failed with a new file"
[[ -e $LANDING/2026/01/03/000000.jpg && $(objects) == 2 ]] || fail "a file still being written was moved"
echo "ok: a file written in the last minute waits"

touch -d '5 minutes ago' "$LANDING/2026/01/03/000000.jpg"
if BUCKET=no-such-bucket ingest; then fail "a failed copy should fail the job"; fi
[[ -e $LANDING/2026/01/03/000000.jpg ]] || fail "a failed copy lost the photo"
echo "ok: a failed copy keeps the photo and fails the job"

ingest || fail "retry failed"
[[ $(objects) == 3 && ! -e $LANDING/2026/01/03/000000.jpg ]] || fail "the retry did not move the photo"
echo "ok: the next run picks it up"
