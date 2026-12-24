# AGENTS.md

Working agreement for agents and contributors on **shigoto** (仕事, "work") -
PostgreSQL-backed background job processing for Erlang. Jobs live in Postgres
and are claimed with `FOR UPDATE SKIP LOCKED`, so any node with the DB pool is a
worker: no Redis, no external broker, no coordination. A small OTP library on
[minato](https://hex.pm/packages/minato) + [telemetry](https://hex.pm/packages/telemetry)
+ [seki](https://github.com/Taure/seki) (resilience). Bring your own app.

## Job-correctness scope (the pillars)

These invariants are load-bearing. Weakening any of them is a correctness
regression, not a refactor:

- **At-least-once + idempotent retry.** A claimed job that crashes or times out
  comes back. Delivery is at-least-once, so workers must be idempotent; retries
  re-run `perform/1`. Never design for exactly-once.
- **`FOR UPDATE SKIP LOCKED` claiming.** Each job is claimed by exactly one node
  with no cross-node coordination. The claim query (`shigoto_repo:claim_jobs/3`)
  is the heart of the system - do not replace the locking model.
- **Batch atomicity.** A batch counts a job in the statement that ends the job
  (`counted` in `complete_job/3`, `batch_counts` in `with_dependents/3`). The
  move out of `active` and the insert of the callback job are one transaction
  (`shigoto_batch:settle/2`), so the callback is enqueued exactly once. Never
  count in a statement of its own, never split the move from the insert.
- **Polling is the correctness backstop.** LISTEN/NOTIFY (`shigoto_notifier`) is
  a latency optimisation and is best-effort / at-most-once by the PG protocol.
  The per-queue polling loop MUST stay even when NOTIFY is wired up. Do not
  "drop polling now that notify works" - that is a 3am data-loss bug.
- **The worker behaviour is the extension seam.** `shigoto_worker` (one required
  callback `perform/1` + optional callbacks) is how consumers extend shigoto.
  New per-consumer job types, backoff shapes, or queue features belong behind
  the existing callbacks/config, not as pre-baked modules in core.

Architectural, queue-semantics, or scheduling changes go past the
**`shigoto-architecture-guardian`** agent before implementation - especially any
change driven by a single consumer (asobi, a specific app) or an Oban feature
port without Erlang-idiom adaptation.

## Commands

```bash
rebar3 compile
docker compose up -d        # Postgres 16 on :5556 (db shigoto_test, pw root); SHIGOTO_PG_VERSION picks another
rebar3 eunit                # the *_tests modules; no database
rebar3 mutate -m shigoto_job  # one module at a time, against its own shigoto_job_tests
rebar3 ct                   # CT suites, incl. the lifecycle suite on the real app (needs DB)
rebar3 dialyzer
elp lint                    # ELP lints (~/.local/bin/elp)
rebar3 hank                 # dead-code; ignores worker + middleware behaviours
rebar3 fmt                  # erlfmt (write); CI runs fmt --check
rebar3 xref
rebar3 ex_doc               # fix every new warning
```

Migrations are not hand-written. `shigoto_migration:up/Pool` runs the versioned,
idempotent statement sets (`v1..v8`) against a minato pool and answers
`{error, Reason}` for the first one that fails. A new version is a new
`vN_statements/0` plus a bump of `?SCHEMA_VERSION`, which `up/1` records as the
comment on `shigoto_jobs` and checks to skip a current schema (a CT case fails
when the two disagree). With version 9, take the first clause of `needed/1`
out: it lets version 7 pass as current before PostgreSQL 18, where version 8
builds nothing. Keep the claim order index check in `current/1`: from 18 on a
schema without that index is not current at any version. `down/1` drops the
tables, trigger, and notify function. Edit the versioned statements in
`shigoto_migration.erl`, never scatter DDL elsewhere.

## Pre-push checklist

`fmt --check` -> `xref` -> `dialyzer` -> `elp eqwalize-all` -> `elp lint` -> `hank` -> `eunit` ->
`ct` (against Docker Postgres) -> `ex_doc`, all green. Lint with `elp lint`;
there is no elvis config and no `rebar3_lint` plugin. CI (`Taure/erlang-ci`
ci.yml `@v2.5.0`) runs ct, ex_doc, hank, coverage, elp-lint, elp-eqwalize
(on pull requests, the whole tree), mutation testing (on pull requests),
dependency submission, and SBOM generation plus a Trivy scan of it
(`rebar3_sbom`, the Taure fork); `audit` is disabled for this repo.

Mutation testing (`rebar3_mutate`) scores a module against its own
`<module>_tests`, so only modules with one can be measured. CI mutates
`shigoto_config`, `shigoto_job`, `shigoto_crypto`, `shigoto_error`,
`shigoto_propagator` and `shigoto_cron_parser` whole and fails below 88% (each
is at 90% or above). A change to one of them comes with the eunit cases that
kill its mutants. The modules whose behaviour is a statement or a process
(`shigoto_repo`, `shigoto_executor`, `shigoto_lock`'s wait, `shigoto_callbacks`,
`shigoto_cron`, ...) are covered by the CT suites, which the plugin cannot scope
to a module, and are left out.

Every push to `main` runs release.yml (`@v2.3.2`), once `ci` and every
PostgreSQL major are green, and a release it cuts is published to Hex by
hex-publish.yml through Workload Identity.

## Conventions

- The newest OTP release (`.tool-versions`: erlang 29.2.1, rebar 3.28.0) and
  PostgreSQL 15 to 18; `guides/compatibility.md` is the published policy.
- The `~"..."` sigil for binaries, never `<<"...">>` (see `shigoto_notifier`).
- No `lists:foldl/foldr` - list comprehensions + `maps:from_list`, or explicit
  named recursion. (`shigoto_queue`'s dispatch fold predates this; do not add
  new folds.)
- Logging: `?LOG_*` macros with `#{...}` map reports, never `logger:info/error`
  format strings.
- JSON: OTP `json` module, never thoas/jiffy.
- Docs: OTP `-moduledoc` / `-doc`; ex_doc guides under `guides/`.
- A documented export is API for the rest of 1.x. Plumbing is hidden:
  `-moduledoc false` on `shigoto_job`, `shigoto_error`, `shigoto_lock`,
  `shigoto_reencrypt`, `shigoto_callbacks`, `shigoto_rescuer`, and `-doc false`
  on a helper another shigoto module calls. A new export is hidden unless a
  user is meant to call it; what it does goes in a comment under `-doc false`.
  `rebar3 ex_doc` warns when a doc links to something hidden.
- `meta` keys and batch `callback_args` keys that start with `_shigoto` are
  shigoto's own (`_shigoto_carrier`, `_shigoto_deps`, and `_batch_event`). Put
  the next internal key under that prefix.
- `{vsn, "git"}` in `shigoto.app.src` - version derives from git tags, never
  hand-edited. Do not publish to Hex: the `hex-publish` job does, from the
  tag a release cut.

## Architecture

```
shigoto_sup (one_for_one)
  ├─ shigoto_heartbeat      periodic heartbeat writes; first, so it stops last
  ├─ shigoto_callbacks      runs on_discard/2 in processes of its own
  ├─ shigoto_executor_sup   simple_one_for_one; one process per running job
  ├─ shigoto_queue_sup      one shigoto_queue gen_server per queue
  ├─ shigoto_rescuer        stale-job rescue + the two sweeps, one pass per node
  ├─ shigoto_cron           cron + leader election
  ├─ shigoto_pruner         hourly archive -> prune
  └─ shigoto_notifier       LISTEN/NOTIFY wake-ups (optional)
```

The start order is the stop order reversed, and it is load-bearing: the
heartbeat has to outlive the queues' drain and the executors, or another node
rescues jobs that are still running here.

- **Bulk enqueue.** `insert_all` is one statement for jobs that are not unique.
  With a unique job in the list it is one transaction: every unique lock is
  taken first (ascending, `unique_locks/2`), then runs of plain jobs keep their
  statement and each unique job goes through `placed_unique/5`, the path a
  single unique insert uses.
- **Enqueue.** `shigoto:insert/1,2` -> `shigoto_repo:insert_job` on the
  configured minato pool. With `{repo, Repo}` that is the pool kura_postgres
  started for the repo, and `shigoto_db` joins a kura transaction open in the
  calling process (and opens `shigoto:transaction/1` through kura), so enqueue
  is transactional with the caller's kura writes. kura_postgres is an optional
  runtime integration, not a dependency. An `AFTER INSERT` trigger emits
  `NOTIFY shigoto_jobs_insert` (`shigoto_jobs_insert_<instance>` with
  `instance` set; `shigoto_migration:up/1` replaces the trigger function when
  the configured channel differs).
- **Dequeue.** Each `shigoto_queue` polls every `poll_interval`, claims up to
  `concurrency - active` jobs via `FOR UPDATE SKIP LOCKED` (the locking select
  runs once as `id = ANY(ARRAY(SELECT ... LIMIT n FOR UPDATE SKIP LOCKED))`;
  never `id IN (SELECT ...)`, whose semi join can rescan the subquery and claim
  past the limit; it reads `shigoto_jobs_claim_order_idx`, which only
  PostgreSQL 18 and later are given, so its WHERE and ORDER BY change together
  with that index, and a CT case checks the plan),
  and starts one monitored executor per
  job under `shigoto_executor_sup`. Weighted / fair (partition-key) claiming and
  pause/resume live here.
- **Retry / backoff.** On error, timeout, or crash the executor records a
  structured failure and leaves the job `retryable` with `scheduled_at` at the
  end of its backoff; the claim takes due `available` and `retryable` jobs
  alike, so nothing has to promote it. Delay is the
  worker's `backoff/2` or the default `min(round(Attempt^4) + jitter(1..30),
  1800)` seconds. At `max_attempts` the job is `discarded` and `on_discard/2`
  fires, through `shigoto_callbacks:discarded/1`: a user callback never runs
  in a queue, a sweep or the process of an API caller, and is bounded in time
  and number. `{snooze, Secs}` reschedules and raises `max_attempts` by one, giving
  back the attempt the claim counted.
- **Executor.** One `shigoto_executor` per running job. It traps exits and
  runs `perform/1` in a linked process, so neither outlives the other.
  `shigoto_executor:stop/2` ends a run early (local cancel, or the heartbeat
  finding the claim gone) and writes nothing. A run the supervisor stops at
  shutdown did not fail: it gives its claim back in one fenced write
  (`shigoto_repo:release_job/2`, `available` with the attempt returned, the
  snooze rule), so a deploy never uses up an attempt. Fanout jobs run
  unclaimed and never write to their row.
- **A job this node cannot run.** An unknown worker, or a gate that gave no
  answer, is not the job's fault: the executor puts the job back without an
  attempt (`shigoto_repo:put_back_job/4`) and the reason goes into `errors` as
  an entry marked `snoozed`. Those entries are the count: after
  `unrunnable_snooze_limit` in a row (`shigoto_error:put_backs/1`) the attempt
  fails instead. Nothing may put a job back without a bound; a new cause goes
  through the same path. `errors` keeps 50 entries, which is why the limit
  stops at 50.
- **Notify + polling fallback.** `shigoto_notifier` LISTENs via a
  minato listener, pokes the matching queue to `poll`, and reconnects on drop;
  the timed poll loop always runs underneath it. A payload only names a queue;
  unknown names are dropped and a queue is poked at most once per
  `notify_min_interval`, since anyone who can connect can `NOTIFY`.
- **Batches.** `shigoto_batch` groups jobs and runs a callback worker when the
  last one ends. Counting is part of the job's own statement; `settle/2` then
  finishes a batch with a full count, and `settle_finished/1` on the rescuer's
  tick settles one a stopped node left `active`. `settle/2` locks the batch row
  and checks the callback (worker known here, args readable) before it writes:
  a node that cannot run the callback leaves the batch `active` for one that
  can, so `callback_*` always means the callback job exists. A retried job is taken out of
  `discarded_jobs` (`retrying/1` in `shigoto_repo`).
- **Cron.** `shigoto_cron` runs each pass in a transaction that takes
  `pg_try_advisory_xact_lock`, so one node schedules at a time, and stores each
  entry's `last_scheduled_at` in `shigoto_cron` in the same transaction, so a
  minute is scheduled once; it catches up on the last hour after downtime. The
  minute comes from PostgreSQL's clock and the stored minute only moves forward
  (`GREATEST` in the upsert), so node clock skew cannot reschedule a minute.
- **Dependencies.** A job with `depends_on` is not claimable until the array is
  empty. Completion removes the id and adds the result to `deps_results`. A
  dependency that is discarded or cancelled has failed: every statement that
  can fail a job (`fail_job`, `discard_job`, `cancel_job`, `cancel_by`, the
  rescue) ends in the same CTE tail (`with_dependents/2` in `shigoto_repo`),
  which walks the waiting jobs recursively and releases, cancels or discards
  each by its `on_dependency_failure` (job column, else the app default). A
  dependency already finished at insert is not waited for. Inserting cannot
  create a cycle (no id yet), so there is no cycle check. A statement only
  sees the dependents committed before it began, so the rescuer's pass also runs
  `shigoto_repo:release_stuck_dependents/1` for jobs waiting on a job that has
  ended or is gone. A job cancelled or discarded for a failed dependency keeps
  the id in `depends_on` (only a job released to run loses it), so a retried
  job waits on it again and that pass re-applies its policy. With a key, the
  ids a job is inserted to wait for are sealed into its `meta`
  (`_shigoto_deps`, `waiting_for/2` in `shigoto_repo`), and
  `shigoto_job:opened/1` hands it no result of another job: a result is bound
  to its producer, not to its reader. A row without the list is accepted
  until `require_encrypted` is set under write format `v2` (the format in
  effect, so a default left in a running node counts as `v2`);
  `shigoto_reencrypt` writes the list.
- **Context propagation.** `shigoto_propagator` is a behaviour (`inject/0`,
  `attach/1`, `detach/1`) named by the `propagator` setting; shigoto has no
  tracing dependency. The carrier is stamped into `meta` under
  `<<"_shigoto_carrier">>` in `shigoto_repo:insert_job/3` and `insert_all/3`
  (the only two ways a job gets in), attached in the executor and in the
  `perform/1` process, and is in the metadata of `[shigoto, job, start|stop|
  exception]`. Bounded (32 entries, 4096 bytes); a propagator that raises or
  oversteps is logged and never fails an insert or a job.
- **Stale rescue.** Heartbeats + `shigoto_rescuer`, one process per node whose
  pass (every `rescue_interval`, under an advisory try-lock so nodes never
  pass at once; a node without queues does not pass) runs the rescue, the
  stuck-dependents sweep and the batch sweep. The lock is held by a process
  of its own: the statements must stay in their own transactions. It takes
  back zombie jobs whose owner died (threshold `heartbeat_interval * 2`,
  claiming counts as the first heartbeat). A rescued job is re-queued, or
  discarded at `max_attempts` like a failed last attempt, so a job that kills
  its node cannot loop. Heartbeats and outcomes are fenced on `(id, attempt)`:
  a run whose job was rescued and claimed again writes nothing.
- **Resilience** (via seki): per-worker rate limit, circuit breaker, local +
  global (Postgres advisory) bulkhead concurrency, and CoDel load shedding.
  `shigoto_resilience:admit/2` runs the gates; a gate that raises or cannot
  take its lock answers `gate_failed` and the job is put back (see above). No
  gate fails open.
- **Rows are untrusted.** A row is data that anyone with write access to the
  table could have put there. `shigoto_job:worker/1` checks the worker name
  (existing atom, `workers` allow-list, exports `perform/1`) before
  `shigoto_job:opened/1` decrypts anything; never call into a module named by
  a row, or decrypt a column, any other way. Rows travel still encrypted
  (queue, executor state, telemetry); only the run sees plaintext. A job map
  goes into a log or error term through `shigoto_job:redact/1`, a failure
  reason through `shigoto_error`.
- **Encryption.** `shigoto_crypto:seal/2` and `open/2` take the context a value
  belongs to (`{args | meta | cron_args | callback_args, Worker}` or
  `{result, JobId}`). v2 frames (`encryption_write_format` `v2`, the
  default from 3.0, which 2.1 reads) are bound to it; v1 frames, what 1.10
  reads, are not. A default write format must be one the previous release
  reads, and the format written one `encryption_read_formats` reads (checked
  at boot). A value that does not
  open is an error, never passed on. `shigoto_reencrypt` rewrites stored
  values in the current format. A `unique_key` is an HMAC with a key
  configured. The unique fields in the clear are only looked for, which sends
  them to PostgreSQL as a parameter, while a row still stores them that way
  (`shigoto_repo:raw_unique_keys/1`, kept per node: from boot, after a
  reencrypt on that node, and looked up again on the rescuer's tick while it
  is `true`, which is how the other nodes learn of a reencrypt; a check that
  fails is kept as `unanswered`, read as `true` and logged once). Never add
  another statement that takes job args in the clear as a parameter while a
  key is set.
- **Advisory locks.** Every lock goes through `shigoto_lock`, which only uses
  `pg_try_advisory_xact_lock` with a bounded retry. Never add a blocking
  `pg_advisory_xact_lock`: any database role can hold any key forever.

## Gotchas

- The driver is minato (since "feat: run on minato", #48). Do not propose a
  driver swap without first benchmarking the candidate on a real
  insert/claim/complete loop.
- `shigoto_db` decodes rows as maps with atom keys. Match `#{rows := [#{col :=
  V}]}`, never tuple rows; tuple matches silently never match.
- CT suites need Docker Postgres (`:5556`, or set `SHIGOTO_TEST_DB_PORT`); they exercise the real locking and
  transactions - do not stub the DB out of them.
- `elp eqwalize-all` reports no errors (after `rebar3 as test compile`), src
  and test, and CI fails a pull request that adds one. CI runs it on OTP 28:
  `mise exec erlang@28.4.1 -- elp eqwalize-all`. `max/2` and `min/2` answer
  `term()` to it: use a guard or a small specced function.
  No `eqwalizer:fixme`/`ignore`, no `nowarn`. `dynamic()` only where a value
  comes from outside (kura, connection options, a configured fun). eqwalizer
  loses the element type through `lists:foreach/usort/join/enumerate/sublist`
  and `hd/1`: use a comprehension, a pattern or a specced recursion. Settings
  are read through the typed readers in `shigoto_config`.
- `insert` returns `{ok, {conflict, Job}}` for unique-conflict debounce/replace,
  not an error. Handle the conflict tuple.
- No node ends a fanout job. Nothing may wait for one: a job with `batch` for
  a fanout queue is refused at insert, and the stager leaves fanout queues
  out.
- Settings fail in one shape, `{shigoto_config, {invalid, Setting, Value}}`,
  and `shigoto_config:check/0` reads every one of them at boot. A new setting
  gets a reader there and a line in `check/0`.
- A connection map (`notifier`, `shigoto_db:start_pool/2`) goes through
  `shigoto_db:connection/1`. minato's options are handed on as written
  (`?AS_WRITTEN`; a new one is added there), a key nothing reads is warned
  about, and what minato refuses starts nothing and fails `check/0` for
  `notifier`. Never rewrite an option so that minato takes it.
- A failure reason is a class and a reason only with its stacktrace
  (`{Class, Reason, Stack}`). Pass a caught exception to `shigoto_error` that
  way, with `[]` when there is no stack; a two-tuple is a term `perform/1`
  answered.

## Tests

`test/` holds the CT suites (`shigoto_core_SUITE`, `shigoto_features_SUITE`,
`shigoto_integration_SUITE`, `shigoto_lifecycle_SUITE`, `shigoto_boot_SUITE`,
`shigoto_cron_SUITE`, `shigoto_kura_SUITE`, `shigoto_security_SUITE`,
`shigoto_cluster_SUITE`), a bench suite
(`shigoto_bench_SUITE`), the eunit modules, and small `*_worker.erl` fixtures.
Add or update tests alongside every change. Use `shigoto:drain_queue/1,2` for
deterministic synchronous processing in tests. Keep the fixture workers minimal.

A test waits for what it needs with `?wait_until` or `?wait_match` from
`proctor/include/wait.hrl` (the suites' `wait_for/1` and `await/2` are built
on them), never a fixed `timer:sleep/1`. A sleep is left only where a case
checks that nothing happens within a time. Every wait and
interval in `src/` comes from configuration, so a test can shorten it rather
than sleep through it.

Run the suites with `rebar3 proctor ct`, which leaves out the test cases
tagged `bench` (`{proctor, [{exclude, [bench]}]}` in `rebar.config`). Plain
`rebar3 ct` runs them too. `rebar3 proctor ct --only bench` runs the
benchmarks: they print numbers and check nothing. A case whose time is only a
wait in shigoto is tagged `slow` in its info function; the PostgreSQL jobs in
CI run `--exclude slow`, since the `ci` job has run those already. The weekly
run and a run started by hand leave nothing out. A case that needs the boot to
give up on a migration should have it refused (`refused_migration/0` in
`shigoto_boot_SUITE`), not locked out: a lock costs five attempts some seconds
apart.

Most suites call `shigoto_repo` directly to move a job along. That proves the
statements, not the system: a queue that never claims `retryable` jobs passes
every one of them. `shigoto_lifecycle_SUITE` is the suite that runs the real
application (queue, executor, heartbeat, rescue, stager, notifier, pruner)
and only inserts a job and watches what happens to it. A change to how a job
moves between states needs a case there, written to fail first.
`shigoto_lifecycle_worker` reports each run to the test process and does what
it is told (`return`, `crash`, `die`), so a case controls a job from outside.
It also holds the cases that make PostgreSQL refuse a write (`refusing/2`, a
trigger that raises) or drop every connection.

`shigoto_cluster_SUITE` starts a second node with `peer`. The two share only
the database, as two shigoto nodes do, so its cases read what happened from
the rows: every job claimed once, a job whose node died run again elsewhere, a
cancel reaching the node that runs the job, one cron job per minute.

CI runs `rebar3 ct` on PostgreSQL 15 to 18 (`postgres` job in ci.yml), and a
release needs every one of them green. Locally:
`SHIGOTO_PG_VERSION=18 docker compose up -d --wait`. The `pgbouncer` compose
profile puts PgBouncer in transaction mode on :5557; the lifecycle suite runs
through it with `SHIGOTO_TEST_DB_PORT=5557 SHIGOTO_TEST_LISTEN_PORT=5556`.

## Git and PRs

Conventional commits (`feat:`, `fix:`, `chore:`, `docs:`, `test:`, `refactor:`).
Always branch and open a PR - never push to `main`. No `Co-Authored-By` trailer
and no "Generated with Claude Code" branding on any commit or PR. Every merge to
`main` tags a release via `Taure/erlang-ci` release.yml, so keep each PR
coherent.

`CHANGELOG.md` is generated by git-cliff from `cliff.toml` and is never edited
by hand; text that has to be written goes in the `header` there. Nothing can
commit to `main` after a merge, so the pull request carries the file: end it
with `git cliff -o CHANGELOG.md`, committed as `chore(changelog): regenerate`
(a subject the changelog leaves out). The `Changelog` job fails a pull request
whose file differs from what its branch generates; dependabot's are not
checked and show up at the next regeneration. The newest section is headed
`[unreleased]` until the pull request after the release names it.
A commit that was undone before a release, and the one that undid it, are
listed by SHA in `.cliffignore` so the changelog does not announce either.
