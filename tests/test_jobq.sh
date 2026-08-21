#!/usr/bin/env bash
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export JOBQ_ROOT="$TMP/queue"
export JOBQ_CONFIG="$ROOT/config/jobq.json"
# shellcheck source=../lib/jobq.sh
. "$ROOT/lib/jobq.sh"

fail() { printf 'not ok: %s\n' "$1" >&2; exit 1; }
pass() { printf 'ok: %s\n' "$1"; }

id="$(add_job 'printf hello')"
[ -n "$id" ] || fail 'add returns id'
[ -f "$JOBQ_ROOT/pending/$id.job" ] || fail 'job lands in pending'
pass 'add'

claimed="$(claim_next alice)"
[ "$claimed" = "$id" ] || fail 'claim returns id'
[ -f "$JOBQ_ROOT/claimed/$id.job" ] || fail 'job moves to claimed'
grep -q 'owner=alice' "$JOBQ_ROOT/claimed/$id.claim" || fail 'owner recorded'
pass 'claim'

done="$(complete_job "$id")"
[ "$done" = "$id" ] || fail 'done returns id'
[ -f "$JOBQ_ROOT/done/$id.job" ] || fail 'job moves to done'
[ ! -f "$JOBQ_ROOT/claimed/$id.claim" ] || fail 'claim sidecar removed'
pass 'done'

status="$(show_status)"
printf '%s\n' "$status" | grep -q '^pending=0$' || fail 'pending count'
printf '%s\n' "$status" | grep -q '^done=1$' || fail 'done count'
pass 'status'
