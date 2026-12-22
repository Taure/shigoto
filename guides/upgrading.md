# Upgrading

## From 3.0.1

Args are now JSON-encoded with the keys of every object in sorted order. Before,
a map with atom keys was written in the order the atoms were created on the
node, which can differ between nodes and change with a build, and a map of more
than 32 keys in an order that changed between OTP 28 and 29. A unique job's
`unique_key` and advisory locks are made from those bytes, so two nodes could
both insert the same unique job.

Args whose maps have only binary keys, and at most 32 of them, are written as
before. For args with an atom-keyed map of two or more keys, or a map of more
than 32 keys, the `unique_key` changes once: a unique job inserted before the
upgrade is not seen as the duplicate of the same job inserted after it, and
during a rolling upgrade an old and a new node can each insert one. That
includes cron entries, whose 60-second guard uses `[worker, args]`. To avoid
the one duplicate, let unique jobs with such args finish before upgrading;
workers are idempotent under at-least-once delivery either way.

## From 2.1 to 3.0

3.0 needs PostgreSQL 15 or later. PostgreSQL 14 reached its end of life on
12 November 2026 and is no longer tested; move to a supported server before
or with this upgrade. Nothing in the schema changes.

With an encryption key configured, 3.0 writes `v2` frames unless
`{encryption_write_format, v1}` is set; 2.1 writes `v1` unless told otherwise.
1.11 and later read both, so from 1.11 a rolling upgrade, and a rollback to
2.1, need no setting. While a node on 1.10 or earlier can claim jobs, set
`{encryption_write_format, v1}`.

3.0 does not start when the write format is not in
`encryption_read_formats`, or when it is not set and either
`require_encrypted` is set or `encryption_read_formats` leaves `v1` out
(`{shigoto_config, {invalid, encryption_write_format, Reason}}`). What
`require_encrypted` refuses follows the format: with `v1` plaintext args and
meta, as 2.1 with its default; with `v2` plaintext results and batch callback
args as well. A 2.1 node with `require_encrypted` and no write format writes
`v1`: set `{encryption_write_format, v1}` to keep that, and move to `v2` as
[Upgrading encryption](encryption.md#upgrading-encryption) describes. Keep
the setting: a node rolled back to 2.1 writes `v1` unless told otherwise.

Restart nodes into 3.0 rather than upgrade a running release: the boot
checks above run only at start. Changed while the application runs, a write
format left to the default is `v2` for `require_encrypted` as well, so a node
with `require_encrypted` refuses the plaintext results 2.1 wrote.

Changed while the application runs to a format the node does not read, an
insert raises `{shigoto_crypto, {format_not_read, Format}}` in its caller and
a job that completes fails its attempt with `{format_not_read, Format}`, after
`perform/1` has run.

Run `shigoto:reencrypt()` from a 3.0 node once no 2.1 node is left: run on
2.1 it writes `v2` results and callback args back in the clear. See
[Upgrading encryption](encryption.md#upgrading-encryption).

`shigoto_crypto:decrypt/1` opens `v1` frames only. Read
jobs with `shigoto:get_job/1`.

A job's `priority` is an integer from -100 to 100. An insert with another
value, set on the job or answered by the worker's `priority/0`, answers
`{error, {invalid_priority, Priority}}` and inserts nothing, in the testing
modes as well. A cron entry whose worker answers one is skipped, as an entry
with an invalid `queue/0` is. Jobs already stored keep their priority and are
claimed as before.

A batch whose callback worker answers one is not settled: it stays `active`
and `shigoto_batch_callback_unrunnable` is logged, as for a callback worker a
node does not have, until the worker is fixed.

Before you upgrade, look for priorities outside the range in your code
(`priority() ->` in workers, `priority =>` in inserts) and in the database:

```sql
SELECT DISTINCT worker, priority FROM shigoto_jobs WHERE priority NOT BETWEEN -100 AND 100;
SELECT name, worker, priority FROM shigoto_cron WHERE priority NOT BETWEEN -100 AND 100;
```

The jobs table only holds the jobs kept by pruning, so a worker that has not
run lately is found in the code, not there. 2.1 nodes keep inserting what
they are given while the upgrade rolls out, so look again once the last of
them is gone. In the testing modes and `perform_job/2,3`, a job that sets no
priority now has its worker's `priority/0`, not 0. Nothing else changes, and
2.1 and 3.0 nodes can run side by side.

## From 2.0 to 2.1

2.1 adds an index for claiming on PostgreSQL 18 and later. Nothing changes in
a worker or in configuration, and 2.0 and 2.1 nodes can run side by side.

### On PostgreSQL 18 and later

`shigoto_migration:up/1` runs on boot as before and takes the schema to
version 8: `shigoto_jobs_claim_order_idx`, a partial index in the order jobs
are claimed. A claim then reads the first due jobs of its queue from the index
and no longer reads and sorts every due one. With 100 000 due jobs in a queue
a claim took about 50 ms and now takes under 1 ms.

- **The build.** The index is built with the jobs table locked, so no node
  claims or inserts until it is done: unnoticed on a small table, longer on
  one of many millions of rows. For such a table build it with
  `CREATE INDEX CONCURRENTLY` before you deploy, as the owner of the tables
  and with the application's `search_path`; the statement is in
  `shigoto_migration:up/1`. The migration then finds it and only records the
  version. A concurrent build that failed leaves an invalid index behind: the
  migration logs `shigoto_claim_index_unusable`, records the version, and
  claims run without the index until you drop it and build it again.
- **The database role.** As for every schema version, run the migration as
  the role that owns the tables. A node whose role may only read and write
  rows starts with its queues held back until the schema is at version 8.
  Such a node now gets `{error, not_owner}` without taking a lock; before, each
  of its retries waited up to 500 ms for the jobs table, and claims and inserts
  on every node waited behind it.

### On PostgreSQL 14 to 17

Nothing to do. A schema at version 7 is current on these servers: the
migration runs nothing and locks nothing.

The index is not built there because it has a cost before PostgreSQL 18. Jobs
that are not due yet are in it as well, and a claim that finds fewer due jobs
than it asks for reads past each of them. That is every claim of a queue that
keeps up with its work: about 6 ms for every 100 000 jobs scheduled for later,
against 0.2 ms without the index. PostgreSQL 18 skips them, one `priority` at a
time, so on 18 too the cost comes back when jobs scheduled for later have many
different priorities: keep `priority` to a few values.

If your queues fall far behind and hold few jobs for later, the index helps on
these servers too, and you can build it yourself with the
`CREATE INDEX CONCURRENTLY` statement in `shigoto_migration:up/1`. Claims use
it and a later migration leaves it in place. `DROP INDEX CONCURRENTLY` takes it
away again.

On PostgreSQL 18 a schema without the index is not current, whatever version
it records. When you move the database to 18, the first node that boots builds
it with the jobs table locked; build it with that statement before then to
avoid the lock. A node whose role does not own the tables has its queues held
back until the index is there.

## From 1.11 to 2.0

2.0 makes two things that 1.x warned about into errors, and moves to minato
2.0. There is no migration from 1.11: jobs in the table are not touched and
1.11 and 2.0 nodes can run side by side. From 1.10, do the steps of
[From 1.10](#from-1-10) as well.

### Before you deploy

1. **Workers, on 1.11 first.** Set `workers` to every worker, batch callback
   and cron worker module the node runs, and deploy that on 1.11, which honours
   it. A module left out shows as a `shigoto_job_unknown_worker` warning while
   the job is put back for a node that runs it. On 2.0 the application does not
   start without the list: `{shigoto_config, {invalid, workers, undefined}}`,
   and a job whose worker a node left out goes back again and again, then uses
   up its attempts once no node runs it.

   A node that only inserts jobs sets `{workers, []}` with `{queues, []}`, and
   `{fanout_queues, []}` if it has them: `[]` with any queue is refused, since
   that node would claim jobs it cannot run. It still needs the worker modules
   loaded, since an insert reads a worker's `queue`, `priority`,
   `max_attempts`, `unique` and `tags` from it.
2. **Connection keys.** A key in a pool's, a listener's or the `notifier`'s
   map that is neither a connection option nor one of a kura repo's is
   refused: `{invalid_option, Key}`, or `{invalid_option, not_an_atom}`. 1.x
   logged `shigoto_connection_keys_not_read` for it and opened the connection
   without it; take out each key that warning named.
3. **minato 2.0, and kura_postgres 2.0 with it.** Only one version of minato
   is in a build, so an application on kura moves to kura_postgres 2.0 in the
   same step. Check `rebar.lock` for minato 2.0.0 or later.

### What minato 2.0 changes through shigoto

- A server that asks for MD5 or for the password itself is refused unless TLS
  has verified the server or `auth` lists the method. A pool or notifier on
  such a server stops connecting: move the server to SCRAM, or add
  `auth => [scram_sha_256, md5]`. While no node connects no job is claimed,
  but none is lost.
- A server error comes back without its message and detail, which can quote
  the row. shigoto already kept only `code`, `constraint` and severity; a
  `pgsql_error` from `shigoto_db:query/4` now has `message => ~"redacted"`
  too. `{minato, [{log_values, true}]}` brings them back, for an incident.
- `password` also takes where it is, `{file, Path}` or `{env, Name}`, read on
  each connect and never stored. An atom password, such as the `false` of an
  unset variable, is refused, and so is a `user` or `database` that is not
  text.

## From 1.10

What changes for an application that runs 1.10 today, and the order to do
things in. Nothing here needs a change in a worker.

### Before you deploy

1. **Encryption.** With a key configured, set `{encryption_write_format, v1}`
   before you deploy. This release writes `v2` by default, which 1.10 cannot
   read: with `v1` it writes what 1.10 writes and reads both formats, so 1.10
   nodes can run beside it and a rollback to 1.10 loses nothing. `v2` comes
   after the upgrade: step 6.
2. **Workers.** Set `workers` to the list of your worker, batch callback and
   cron worker modules. It is optional in 1.x and required from 2.0.
3. **Settings are checked.** Every setting is checked before anything starts,
   and the application does not start with one it cannot run with: a value of
   the wrong type (`poll_interval` as a string), an interval or timeout that is
   zero or negative, an encryption key that is not 32 bytes, an unknown
   `encryption_write_format`, `encryption_read_formats` or
   `on_dependency_failure`, a `workers` that is not a list of modules, an
   `instance` outside `[a-z0-9_]{1,32}`, a `propagator` that is not a
   module implementing `shigoto_propagator`, or a `notifier` minato would not
   connect with (see [minato 1.2](#minato-1-2)). The reason always has one shape,
   `{shigoto_config, {invalid, Setting, Value}}`. In 1.10 such a setting failed
   later, at a timer or in a statement.

### Deploy

4. **Migration.** `shigoto_migration:up/1` runs on boot as before and takes
   the schema to version 7: a partial index for claiming replaces the old one,
   two small partial indexes are added, and `shigoto_jobs` gets the nullable
   column `on_dependency_failure`. It builds the indexes with the jobs table
   locked, so no node claims or inserts until it is done: unnoticed on a small
   table, minutes on one of many millions of rows. For such a table, build the
   three indexes with `CREATE INDEX CONCURRENTLY` before you deploy; the
   statements, and the lock each step takes, are in `shigoto_migration:up/1`.
   The migration then finds them and only changes the catalog. A concurrent
   build that failed leaves an invalid index: the migration answers
   `{error, {invalid_index, Names}}`, changes nothing, and the node starts with
   its queues held back until you drop and rebuild it. 1.10 nodes keep working
   against a version 7 schema, so nodes can be upgraded one at a time.
5. **Database role.** Run the migration as the role that owns the tables. See
   [Security](security.md#the-database-role).

### After every node is upgraded

6. With a key configured, set `{encryption_write_format, v2}` on every node,
   once every node runs this release and you will not roll back to 1.10.
   With `require_encrypted`, set it to `false` until step 8: under `v2` it
   refuses the plaintext results `v1` wrote, until step 7 seals them. See
   [Encryption](encryption.md#upgrading-encryption) for what `v2` adds and why
   it must wait.
7. Run `shigoto:reencrypt()` once. It rewrites jobs, archived jobs and batches
   as `v2`, encrypts what was stored in the clear, replaces every
   `unique_key` with the HMAC under the current key, and gives every waiting
   job the list of jobs it waits for (`_shigoto_deps` in its `meta`). It is
   safe while queues run and can be run again.
8. When it reports `failed => 0` and `skipped => 0`, set
   `{encryption_read_formats, [v2]}` and `{require_encrypted, true}`, and keep
   `{encryption_write_format, v2}`: neither starts without it.
9. Only then remove an old key from `encryption_keys`.

The steps for encryption are described in full in
[Encryption](encryption.md#upgrading-encryption).

### What behaves differently

Running a job:

| | 1.10 | Now |
|---|---|---|
| A failed job with attempts left | stayed `retryable` and never ran again | runs again when its backoff is over. A retry now really happens, so `perform/1` has to be safe to run twice |
| A job whose node died (stale) | put back whatever its attempt count; a job that kills its node ran for ever | put back, or discarded at `max_attempts` like a failed last attempt (`on_discard/2` runs); `errors` gain a `rescued` entry |
| A run whose job was rescued, claimed again or cancelled meanwhile | wrote its outcome over the newer state | writes nothing; `shigoto_job_transition_lost` is logged and `[shigoto, job, lost]` emitted |
| Cancelling a job that is running | the process running `perform/1` carried on to the end | it is stopped (`shutdown`, `kill` after 5 seconds), on whichever node runs it, within one `heartbeat_interval` |
| A job still running when `shutdown_timeout` is over | cut off with its row left `executing`; the rescue put it back and the attempt was used | stopped and given back: `available`, without using an attempt |
| Jobs running while the node shuts down | the heartbeat stopped first, so another node could rescue and rerun a job still running here | the heartbeat runs until the executors have stopped |
| A job naming a module that is not a worker on the node that claims it | crashed the executor, was rescued, ran again | put back for 30 seconds without using an attempt, `unrunnable_snooze_limit` (20) times in a row; then fails with `{unknown_worker,<<"name">>}`, retried, discarded. See [Workers](workers.md#a-job-whose-worker-is-missing) |
| `perform/1` returning something other than `ok`, `{ok, _}`, `{error, _}`, `{snooze, _}` | crashed the executor | fails the attempt |
| A worker with `rate_limit/0` or `concurrency/0` when seki is not running | ran ungated | does not run; the job is snoozed, and after `unrunnable_snooze_limit` (20) snoozes in a row its attempt fails with `gate_failed` |
| `on_discard/2` | ran in the process that discarded the job (an executor, a queue's rescue, the caller of `cancel/1`), for as long as it took | runs in a process of its own, for at most `on_discard_timeout` (60000 ms), 10 at a time, with at most 10000 rows of 64 MB together waiting. See [Workers](workers.md#on_discard-callback) |
| A fanout job | the first node to finish wrote the outcome to the row, and the nodes after it never saw the job | no node writes the row; every node runs it |
| The stale-job rescue and the sweeps | run by every queue of every node | run by one process per node, one node at a time, every `rescue_interval` |
| The seki limiter, bulkhead and breaker of a worker | named by the atoms `shigoto_rl_<worker>`, `shigoto_bh_<worker>` and `shigoto_cb_<worker>` | named `{shigoto_limiter, Worker}`, `{shigoto_bulkhead, Worker}` and `{shigoto_breaker, Worker}`, which is the `name` in seki's telemetry. Needs seki 0.6. A `rate_limit/0` on `seki_backend_pg` gossips under the new name: until every node is upgraded, old and new nodes count on their own, so the cluster as a whole may let through up to twice the limit during the deploy |

What is recorded:

| | 1.10 | Now |
|---|---|---|
| `errors` with an encryption key | the reason as raised, with its values | the shape of the reason; see [Security](security.md#what-is-recorded-about-a-failure) |
| `{error, {Tag, X}}` returned from `perform/1` | recorded as `Tag:X`, like an exception | recorded as the term, `{Tag,X}`, also for `{error, {error, X}}`; only what was raised is `Class:Reason` |
| `errors` of a job that was put back | | has an entry per time, with `snoozed`; an entry without it is a failed attempt |
| `errors` | grew without a bound | the 50 newest entries, 1024 bytes per reason |
| A row whose `worker` is longer than a module name can be (1020 bytes) | written whole to every `errors` entry, log report and event | refused without being looked up; `errors`, logs and events hold its first 255 bytes (255 characters in the entry of a rescue or of a failed dependency) |
| Archiving | copied, then deleted: a job that finished in between was deleted without a copy | one statement deletes and archives |

Inserting:

| | 1.10 | Now |
|---|---|---|
| `insert_all/1,2` | answered, and inserted, the jobs in reverse | in the order given |
| `insert_all/1,2` with a unique worker | inserted duplicates | inserts each unique job once, in one transaction; a duplicate is answered as the job already there. Pass `unique => false` to insert duplicates |
| A unique insert that finds a job which finishes meanwhile | wrote `replace` or `debounce` to the finished job and answered `{ok, {conflict, Job}}`; the new args never ran | inserts the new job |
| `depends_on` a job that has already finished | waited for ever | not waited for; its result is in `deps_results` |
| `depends_on` jobs that depend on one another | refused as a cycle | accepted |
| A job with `batch` for a fanout queue | inserted; the batch never finished | refused: `{error, {fanout_job_in_batch, Queue}}` |
| A unique insert with an encryption key | sent only the HMAC of the unique fields, and did not find a job stored before the key was configured | also finds such a job, by sending the unique fields in the clear, but only while one is stored: each node checks when it starts, the node that ran `shigoto:reencrypt()` when the run ends, and a node that found one again every `rescue_interval` until none is left. See [Encryption](encryption.md#unique-jobs) for what a rollout that turns encryption on node by node does not deduplicate |
| Advisory locks | waited without a bound | at most `advisory_lock_timeout` (5000 ms); a unique insert can answer `{error, {lock_timeout, unique}}` |
| `insert_all/1,2` with more unique jobs than `unique_lock_limit` (1000) allows locks for | | refused: `{error, {too_many_unique_locks, Needed, Limit}}`. Split the list. See [Unique Jobs](uniqueness.md#opting-out-and-bulk-inserts) |
| A unique insert PostgreSQL refuses | raised `transaction_rolled_back` | answers `{error, {pgsql_error, Fields}}`, cut down as in the next row |
| The reason of an insert PostgreSQL refuses, `{error, {pgsql_error, Fields}}` from `insert/1,2` and `insert_all/1,2` | `Fields` was everything PostgreSQL sent, with `message` and `detail` | `Fields` holds `code`, `constraint`, `severity` and `severity_non_localised` only: `message` and `detail` can quote the refused row, args included. Match on `code` or `constraint` |
| `meta` with a key that starts with `_shigoto` | inserted | refused: `{error, {reserved_key, meta, Key}}`. `_shigoto_carrier` is still accepted, to hand over a context by hand |
| `states` of a `unique` map that are not job states | put into the statement as given; a name that is no state matched nothing, so every insert went in | the insert is refused: `{error, {invalid_unique_states, States}}` |

Dependencies and batches:

| | 1.10 | Now |
|---|---|---|
| A dependency that is discarded or cancelled | its dependents ran; after `cancel_by/1` they waited for ever | each dependent runs, is cancelled or is discarded, by `on_dependency_failure` (default `run`), whichever way the dependency ended |
| Retrying a job that was cancelled or discarded for a failed dependency | | it waits on that dependency again, and follows it again if it is still failed. See [Job Dependencies](dependencies.md#retrying) |
| The `meta` of a job with `depends_on`, with an encryption key | as given | also holds `_shigoto_deps`, the ids it was inserted to wait for. With `require_encrypted` and `v2` set, a job without that list is handed no result and fails with `decrypt_failed`: run `shigoto:reencrypt()` first (step 7), which adds it |
| `new_batch/1` with `_batch_event` or a `_shigoto` key in `callback_args` | stored; the callback of a completed batch saw `_batch_event => discard` | refused: `{error, {reserved_key, callback_args, Key}}`. A batch stored that way no longer hands a completed callback the key |
| A cancelled job in a batch | held the batch open | counts as ended; the callback gets `_batch_event => discard` |
| Retrying a discarded job of a batch | the batch could finish one job early | the job is counted again when it ends |
| A batch finished on a node that cannot run its callback | could be left `callback_*` with no callback job | stays `active` until a node that can run the callback settles it. See [Batches](batches.md#a-callback-a-node-cannot-run) |

The API:

| | 1.10 | Now |
|---|---|---|
| `shigoto:cancel/1` on a job that cannot be cancelled | `ok`, and a `cancelled` event | `ok`, and no event |
| `shigoto_repo:claim_jobs/3`, `claim_jobs_fair/3` with an encryption key | answered the jobs decrypted | answer the rows as stored, still encrypted; only the run decrypts |
| `shigoto_repo:complete_job/3`, `fail_job/4`, `snooze_job/3` | wrote by job id, whatever had become of the job since it was claimed | given the claimed job, write only while its claim holds, and answer `{error, lost}` otherwise |
| `shigoto_crypto:decrypt/1` of a frame that does not open | answered the ciphertext | raises `{shigoto_crypto, decrypt_failed}` |
| A statement inside `shigoto:transaction/1` that takes longer than 30 seconds, on a pool whose `timeout` allows that | answered `{error, timeout}` while it went on running, in front of the `COMMIT` | waited for until it ends |
| The same key twice in `encryption_keys` | accepted | the application does not start |
| A setting shigoto cannot use | failed where it was used, each in its own way | the application does not start: `{shigoto_config, {invalid, Setting, Value}}` (step 3) |
| `{require_encrypted, true}` without an encryption key | started, stored and ran plaintext | the application does not start: `{shigoto_config, {invalid, require_encrypted, no_encryption_key}}` |
| `require_encrypted` or `instance` changed to something invalid while the application runs | read as `false`, and as no instance | `require_encrypted` is on unless it is `false`; an invalid `instance` raises `{shigoto_config, {invalid, instance, Value}}` where it is read: in the caller of a unique insert, and in the rescue, cron and staging passes, which fail until it is valid. See [Security](security.md#configuration-is-checked-at-boot) |

### New, and off until you use it

- `encryption_write_format` `v2`: steps 6 to 9.
- `on_dependency_failure`, per job or as a setting. See
  [Job Dependencies](dependencies.md).
- `instance`, for two installations in one database.
- `propagator`, to carry a trace from insert to run. See
  [Context Propagation](context-propagation.md).
- `[shigoto, job, start]`, `[shigoto, job, stop]`, `[shigoto, job, exception]`
  and `[shigoto, job, lost | rescued | transition_failed]` telemetry events.

New in the log: `shigoto_connection_keys_not_read`, a warning when a pool or
the notifier is started with keys that are no option of a connection (see
[minato 1.2](#minato-1-2)), `shigoto_workers_not_listed`, a warning once per
boot while an encryption key is configured and `workers` is not set, and
`shigoto_raw_unique_check_failed`, a warning when a node cannot find out
whether a unique key is still stored in the clear (see
[Encryption](encryption.md#unique-jobs)).

New settings with a default: `on_discard_timeout` (60000),
`unrunnable_snooze_limit` (20), `rescue_interval` (60000),
`advisory_lock_timeout` (5000), `unique_lock_limit` (1000),
`notify_min_interval` (10). They are described
in [Getting Started](getting-started.md).

### minato 1.2

shigoto needs minato 1.2 or later; 1.10 ran on any 1.x. Used together with
kura_postgres, it needs a kura_postgres release that accepts minato 1.2.
rebar3 takes one version of a package for a build, the one asked for nearest
the top of the dependency tree, and does not check it against what the other
dependencies ask for. So look at `rebar.lock` after upgrading: it should hold
minato 1.2.0 or later.

minato 1.2 refuses what 1.1 passed over and ends what 1.1 waited for. Its
[changelog](https://hexdocs.pm/minato/changelog.html) has all of it. This is
what reaches an application through shigoto, in the `notifier` map, in what
`shigoto_db:start_pool/2` is given, and in the statements shigoto runs:

| | minato 1.1 | minato 1.2 |
|---|---|---|
| `ssl_options` without `ssl => true` | ignored, and the connection opened without TLS | refused: `{invalid_option, ssl_options}`. Add `ssl => true`, or take the options out |
| An `ssl` that is not `true` or `false`, such as `"true"` out of the environment | raised in every attempt to connect | refused before anything is started: `{invalid_option, ssl}` |
| `ssl_options` that resume a TLS session (`reuse_sessions` other than `false`, `reuse_session`, `session_tickets` other than `disabled`, `use_ticket`), a `verify` that is neither `verify_peer` nor `verify_none`, or `{handshake, hello}` | handed to `ssl` | refused: `{invalid_option, ssl_options}` |
| `{server_name_indication, disable}` in `ssl_options` | also turned the hostname check off | the certificate is still checked for `host`, and one without it fails the connect: `{tls, {bad_cert, hostname_check_failed}}`. `{verify, verify_none}` is how to turn the check off |
| A pool named `minato_overdue` or `minato_sup` | | refused: `{reserved_name, Name}`. They are minato's own processes |
| A pool to another machine whose options do not mention `ssl` | | minato logs `unencrypted_connection` once when the pool starts. `ssl => false` says it was meant |
| A statement whose answer takes longer than the pool's `timeout` (15 seconds unless the pool was started with another) to arrive whole | read to its end, as long as rows kept coming | cancelled on the server: `{error, {pgsql_error, #{code := ~"57014"}}}`, or `{error, {socket, timeout}}` and a closed connection from a server that goes on sending. What shigoto runs for its queues answers with few rows. `insert_all/1,2` and `cancel_by/1` answer with every job they touched, so a very large call can reach the deadline: split it. A statement of your own through `shigoto_db:query/4` takes a `timeout`, and a pool started with `shigoto_db:start_pool/2` takes one for all of its statements |
| A write the server does not read | waited for ever | fails after the pool's `timeout`: `{error, {socket, timeout}}`, and the connection is closed. `{send_timeout, Ms}` in `socket_options` sets another bound |
| A column no module on the node names: one you added to a shigoto table, or an alias in a statement of your own | keyed by an atom made for it | keyed by its name as a binary. Every column of shigoto's own tables is still an atom |

A refused connection starts nothing. `shigoto_db:start_pool/2` answers
`{error, Reason}` with the reason in the table, and
`{error, {missing_option, user}}` for a map without `user`, where it answered
`{error, invalid_connection}`.

With a `notifier` minato refuses, the application does not start:
`{shigoto_config, {invalid, notifier, {invalid_option, Key}}}`, or
`{invalid, notifier, {missing_option, user}}`. In 1.10 such a notifier never
listened, listened without TLS (`ssl_options` and no `ssl => true`), or
listened because the option that is wrong was not read (a `timeout` of
`"5000"`). Check the `notifier` map before you deploy: this is one more
setting of step 3. A notifier whose server cannot be reached still starts,
and is tried again while the queues poll.

The `notifier` map and `shigoto_db:start_pool/2` now hand every option of a
minato connection on to it, where 1.10 read `host`, `port`, `database`, `user`,
`password`, `ssl`, `ssl_options` and `socket_options` and left the rest out.
A map that held one of the others all along (`timeout`, `connect_timeout`,
`cancel_timeout`, `auth`, `channel_binding`, `parameters`, `transport`,
`prepared_statements`, `frame_opts`) is opened with it from this release on,
and refused if minato does not take its value: a `timeout` of `"5000"` is
`{invalid_option, timeout}`. They are listed in
[Getting Started](getting-started.md#connection-options).

A key that is none of them, such as `sslmode` or a misspelt `ssl_options`, is
left out as before, and the connection is opened as if it had not been given.
That is now said: each time a pool or a listener is started with such keys,
`shigoto_connection_keys_not_read` is logged as a warning that names them.
2.0 refuses them (see [From 1.11 to 2.0](#from-1-11-to-2-0)). The keys of a kura repo's configuration
are not warned about.

### Connection poolers

Nothing changes here: shigoto ran behind PgBouncer in transaction mode before
and does now. The conditions are written down in
[Getting Started](getting-started.md#connection-poolers).
