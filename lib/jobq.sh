# shellcheck shell=bash
# Shared queue primitives for jobq.

JOBQ_HOME="${JOBQ_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
JOBQ_CONFIG="${JOBQ_CONFIG:-$JOBQ_HOME/config/jobq.json}"
QUEUE_ROOT="${JOBQ_ROOT:-$PWD/.jobq}"
MAX_ATTEMPTS="${JOBQ_MAX_ATTEMPTS:-3}"

config_value() {
  local key="$1"
  local file="$2"
  [ -r "$file" ] || return 1
  grep -E "\"$key\"[[:space:]]*:" "$file" | head -n 1 | sed -E 's/.*:[[:space:]]*"?([^",}]*)"?.*/\1/' | tr -d '[:space:]'
}

load_config() {
  local value
  if [ -r "$JOBQ_CONFIG" ]; then
    value=$(config_value queue_root "$JOBQ_CONFIG" || true)
    if [ -n "${value:-}" ] && [ -z "${JOBQ_ROOT:-}" ]; then
      QUEUE_ROOT="$value"
    fi
    value=$(config_value max_attempts "$JOBQ_CONFIG" || true)
    if [ -n "${value:-}" ] && [ -z "${JOBQ_MAX_ATTEMPTS:-}" ]; then
      MAX_ATTEMPTS="$value"
    fi
  fi
  case "$QUEUE_ROOT" in
    /*) : ;;
    *) QUEUE_ROOT="$PWD/$QUEUE_ROOT" ;;
  esac
}

queue_dir() {
  printf '%s/%s' "$QUEUE_ROOT" "$1"
}

init_queue() {
  load_config
  mkdir -p "$(queue_dir pending)" "$(queue_dir claimed)" "$(queue_dir done)" "$(queue_dir logs)"
}

now() {
  date -u '+%Y-%m-%dT%H:%M:%SZ'
}

new_id() {
  printf '%s-%s-%s' "$(date +%s)" "$$" "$RANDOM"
}

lock_queue() {
  local lock
  local tries=0
  lock="$(queue_dir .lock)"
  while ! mkdir "$lock" 2>/dev/null; do
    tries=$((tries + 1))
    if [ "$tries" -ge 50 ]; then
      printf 'jobq: queue lock busy\n' >&2
      return 1
    fi
    sleep 0.1
  done
}

unlock_queue() {
  rmdir "$(queue_dir .lock)" 2>/dev/null || true
}

add_job() {
  local command_text="$1"
  local id created
  [ -n "$command_text" ] || { printf 'jobq: empty command\n' >&2; return 2; }
  init_queue
  id="$(new_id)"
  created="$(now)"
  printf 'id=%s\ncommand=%s\ncreated_at=%s\nattempts=0\n' "$id" "$command_text" "$created" > "$(queue_dir pending)/$id.job"
  printf '%s\n' "$id"
}

next_pending() {
  find "$(queue_dir pending)" -maxdepth 1 -type f -name '*.job' | sort | head -n 1
}

claim_next() {
  local owner="${1:-${USER:-worker}}"
  local file id claimed
  init_queue
  lock_queue || return 1
  file="$(next_pending)"
  if [ -z "$file" ]; then
    unlock_queue
    return 1
  fi
  id="$(basename "$file" .job)"
  claimed="$(queue_dir claimed)/$id.job"
  mv "$file" "$claimed"
  printf 'owner=%s\nclaimed_at=%s\n' "$owner" "$(now)" > "$(queue_dir claimed)/$id.claim"
  unlock_queue
  printf '%s\n' "$id"
}

complete_job() {
  local id="$1"
  local claimed done_file
  [ -n "$id" ] || { printf 'jobq: missing job id\n' >&2; return 2; }
  init_queue
  claimed="$(queue_dir claimed)/$id.job"
  done_file="$(queue_dir done)/$id.job"
  if [ ! -f "$claimed" ]; then
    printf 'jobq: job not claimed: %s\n' "$id" >&2
    return 1
  fi
  mv "$claimed" "$done_file"
  rm -f "$(queue_dir claimed)/$id.claim"
  printf '%s\n' "$id"
}

list_jobs() {
  local state="${1:-pending}"
  local dir file id
  init_queue
  dir="$(queue_dir "$state")"
  if [ ! -d "$dir" ]; then
    printf 'jobq: unknown state: %s\n' "$state" >&2
    return 2
  fi
  for file in "$dir"/*.job; do
    [ -e "$file" ] || continue
    id="$(basename "$file" .job)"
    printf '%s\n' "$id"
  done
}

show_status() {
  local pending claimed done
  init_queue
  pending=$(find "$(queue_dir pending)" -maxdepth 1 -type f -name '*.job' | wc -l | tr -d ' ')
  claimed=$(find "$(queue_dir claimed)" -maxdepth 1 -type f -name '*.job' | wc -l | tr -d ' ')
  done=$(find "$(queue_dir done)" -maxdepth 1 -type f -name '*.job' | wc -l | tr -d ' ')
  printf 'pending=%s\nclaimed=%s\ndone=%s\n' "$pending" "$claimed" "$done"
}

usage() {
  cat <<'USAGE'
jobq - file-backed job queue
usage:
  jobq add <command>
  jobq claim [owner]
  jobq done <id>
  jobq list [pending|claimed|done]
  jobq status
USAGE
}
