# jobq-shell

A file-backed job queue for shell profiles. Jobs are ordinary files; moving a file between `pending`, `claimed`, and `done` changes its state. The CLI entry point is `bin/jobq`, and defaults live in `config/jobq.json`.

## Quick start

```sh
export JOBQ_ROOT="$HOME/.local/state/jobq"
bin/jobq add 'make build'
bin/jobq add 'run migrations'
bin/jobq claim alice
bin/jobq done <id>
bin/jobq status
```

The `claim` command prints the id it moved. Pass that id to `done` when the work finishes.

## Sample session

```console
$ bin/jobq add 'printf "hello\n"'
1750000000-8123-1842
$ bin/jobq claim alice
1750000000-8123-1842
$ bin/jobq status
pending=0
claimed=1
done=0
$ bin/jobq done 1750000000-8123-1842
1750000000-8123-1842
$ bin/jobq status
pending=0
claimed=0
done=1
```

## Commands

| Command | Behaviour |
| --- | --- |
| `add <command>` | Writes a new job into `pending` and prints its id. |
| `claim [owner]` | Moves the oldest pending job into `claimed` and records the owner. |
| `done <id>` | Moves a claimed job into `done` and removes its claim sidecar. |
| `list [state]` | Prints job ids for `pending`, `claimed`, or `done`. |
| `status` | Prints counts for each state. |

## How it works

The queue root contains four directories: `pending`, `claimed`, `done`, and `logs`. A job file is named `<id>.job` and contains a small key-value record. Claiming is a rename plus a `<id>.claim` sidecar. Because renames are atomic on one filesystem, two workers cannot claim the same file.

A `mkdir` lock guards the short claim section. The lock is removed after the move; stale locks can be cleared by removing `.lock` when no worker is active.

## Configuration

`config/jobq.json` is read when `JOBQ_CONFIG` is set, or from the repository default. Environment variables override file values.

| Key | Default | Meaning |
| --- | --- | --- |
| `queue_root` | `.jobq` | Directory for state folders. Relative paths resolve from the current directory. |
| `max_attempts` | `3` | Reserved retry ceiling for workers. |
| `claim_timeout_seconds` | `300` | Advisory timeout for a claim. |
| `default_owner` | `local` | Owner label used when `claim` gets no argument. |

## Development and tests

```sh
bash -n bin/jobq lib/jobq.sh tests/test_jobq.sh
shellcheck -S error bin/jobq lib/jobq.sh tests/test_jobq.sh
bash tests/test_jobq.sh
```

The tests use a temporary queue root and do not touch your real queue.

## Limits

The queue is local to one machine and one filesystem. It does not retry failed jobs, schedule future work, or deduplicate commands. Use one worker per queue root unless you add a stronger lock.

## License

MIT. See `LICENSE`.
