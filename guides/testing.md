# Testing

Shigoto provides helpers for testing workers and job workflows without
running background queue processes. The `perform_job/2,3` runner and the
`inline`/`manual` testing modes need **no database at all**; `drain_queue/1`
runs against a real pool for integration tests.

## perform_job — run a worker with no database

`shigoto:perform_job/2,3` runs a worker through the same perform path production
uses (the middleware chain and `deps_results` injection) and returns the raw
worker result. No database, no queue, no retry, and no resilience gating (rate
limits, circuit breakers, concurrency caps are skipped). It is a pure in-process
unit-test runner.

```erlang
ok = shigoto:perform_job(email_worker, #{~"to" => ~"user@test.com"}),

{ok, #{~"produced" := 42}} =
    shigoto:perform_job(sum_worker, #{~"action" => ~"produce", ~"value" => 42}),

{error, _} = shigoto:perform_job(flaky_worker, #{~"action" => ~"fail"}).
```

Pass predecessors' results (exactly as a real dependent would receive them) via
`deps_results` in the third-argument options:

```erlang
{ok, _} = shigoto:perform_job(
    rollup_worker, #{~"action" => ~"consume"},
    #{deps_results => #{41 => #{~"n" => 7}}}
).
```

Other options: `attempt`, `max_attempts`, `queue`, `id`, `meta`, `tags`,
`priority`, `timeout`.

## Testing modes and enqueue assertions

Arm a testing mode so `insert/1,2` and `insert_all/1,2` stop persisting. Because
these modes change persistence, arming them requires **two** keys — a mode value
that leaks into production without the confirmation key falls back to the real
persisted path and logs an error, so it can never silently drop jobs:

```erlang
application:set_env(shigoto, testing, manual),
application:set_env(shigoto, testing_confirm_no_persistence, true).
```

- `manual` captures inserted jobs in a **process-local** buffer without running
  or persisting them.
- `inline` runs each inserted job synchronously and keeps no row; a job that
  returns `{error, _}` raises `{shigoto_inline_job_failed, Worker, Reason}`.
  It runs a worker whether or not `workers` lists it, so a worker left out
  of `workers` passes here and is put back in production. Test the list
  itself: assert that each worker your code inserts is in
  `shigoto_config:workers()`.

Assert on what your code enqueued with `m:shigoto_testing`:

```erlang
enqueue_signup_jobs(User),
shigoto_testing:assert_enqueued(#{worker => welcome_email_worker}),
shigoto_testing:assert_enqueued(#{args => #{~"user_id" => 5}}),
shigoto_testing:refute_enqueued(#{queue => ~"sms"}),
[_ | _] = shigoto_testing:all_enqueued().
```

Filters: `worker`, `queue`, `args` (containment), `tags` (containment), `state`.
Call `shigoto_testing:reset/0` in `init_per_testcase` to clear the buffer.

`manual` capture is per-process — it sees enqueues made by the calling process,
not by other processes it spawns. For cross-process expectations, use a real test
pool: outside `manual` mode the assertions query the pool via `find_jobs`, so the
same assertions work against a live database. With an encryption key
configured, an `args` filter there raises
`{shigoto_testing_query_failed, args_filter_unsupported_with_encryption}`,
since the stored args are ciphertext.

Note: `batch`, `depends_on`, and `unique` are no-ops under `inline`/`manual`
(shigoto logs a warning). Exercise those against a real pool with `drain_queue/1`.

## drain_queue

The primary testing tool is `shigoto:drain_queue/1`, which synchronously
claims and executes all available jobs in a queue:

```erlang
-include_lib("stdlib/include/assert.hrl").

my_test(_Config) ->
    %% Insert a job
    shigoto:insert(#{
        worker => my_email_worker,
        args => #{<<"to">> => <<"test@example.com">>}
    }),

    %% Execute all jobs synchronously
    ok = shigoto:drain_queue(<<"default">>),

    %% Assert the side effect happened
    ?assert(email_was_sent(<<"test@example.com">>)).
```

With a timeout:

```erlang
ok = shigoto:drain_queue(<<"emails">>, #{timeout => 10000}).
```

## Test Setup

A typical CT suite for shigoto tests:

```erlang
-module(my_jobs_SUITE).
-behaviour(ct_suite).
-include_lib("stdlib/include/assert.hrl").

-export([all/0, init_per_suite/1, end_per_suite/1,
         init_per_testcase/2, end_per_testcase/2]).
-export([test_email_job/1]).

-define(POOL, my_test_pool).

all() -> [test_email_job].

init_per_suite(Config) ->
    {ok, _} = shigoto_db:start_pool(?POOL, #{
        host => "localhost",
        port => 5432,
        database => "my_app_test",
        user => "postgres",
        password => "postgres",
        pool_size => 5
    }),
    application:set_env(shigoto, pool, ?POOL),
    ok = shigoto_migration:up(?POOL),
    Config.

end_per_suite(_Config) ->
    ok.

init_per_testcase(_TestCase, Config) ->
    Config.

end_per_testcase(_TestCase, _Config) ->
    _ = shigoto_db:query(?POOL, <<"DELETE FROM shigoto_jobs">>, []),
    ok.

test_email_job(_Config) ->
    {ok, Job} = shigoto:insert(#{
        worker => my_email_worker,
        args => #{<<"to">> => <<"user@test.com">>}
    }),
    ?assertEqual(<<"available">>, maps:get(state, Job)),
    ok = shigoto:drain_queue(<<"default">>).
```

In an app on kura, start the repo instead and set `{repo, my_app_repo}`;
shigoto then runs on the repo's pool.

## With kura_sandbox

In an app on kura, check the repo out of `kura_sandbox` per test and jobs join
the sandbox like the repo's own writes: inserted in the test's transaction,
visible to the test's kura reads, and rolled back at `kura_sandbox:checkin/1`.
What the test inserts needs no deleting between tests. This needs kura 2.24
and kura_postgres 1.1.7 or later.

```erlang
init_per_testcase(_Case, Config) ->
    ok = kura_sandbox:checkout(my_app_repo),
    Config.

end_per_testcase(_Case, _Config) ->
    kura_sandbox:checkin(my_app_repo).

welcome_email_is_sent(_Config) ->
    {ok, _Job} = shigoto:insert(#{worker => welcome_email_worker, args => #{}}),
    ok = shigoto:drain_queue(~"default").
```

- `shigoto:insert/1,2` from the test process, from a process it allowed with
  `kura_sandbox:allow/3`, or from any process with `#{shared => true}`, runs on
  the sandbox connection, inside or outside `my_app_repo:transaction/1`.
- `shigoto:transaction/1` is a savepoint there, as `my_app_repo:transaction/1`
  is: a raise undoes only its own writes and jobs and the test carries on.
  Inside `my_app_repo:transaction/1` it joins that transaction, as it does
  outside the sandbox. The savepoint
  needs `{repo, my_app_repo}` naming the repo module. With `pool`, or `repo`
  naming a pool override, it runs directly on the sandbox connection, and a
  raise is undone only at checkin.
- shigoto's own processes (queues, stager, cron, pruner, heartbeat) stay out of
  the sandbox even when it is shared, so they never see or run a test's jobs.
  Run them from the test with `drain_queue/1`, which claims and completes them
  in the sandbox, and set `{queues, []}` in the test config.
- A worker's `perform/1` runs in a process of its own. With a shared checkout it
  uses the sandbox too; with one that is not shared, what it reads and writes
  is outside the sandbox, so check out shared for a worker that uses the
  database. That holds for `perform_job/2` too.
- Migrate before checking out: `shigoto_migration:up/1` inside the sandbox
  is rolled back at checkin.
- A transaction-level advisory lock is held until checkin. A unique insert, a
  drained `global_concurrency/0` worker, `shigoto_cron:schedule_once/0` and
  `shigoto_migration:up/1` take one, so another connection inserting the same
  unique key waits for the test to end.
- A unique insert opens a transaction. Two processes sharing the sandbox that
  make one at the same time, or one that makes one while the owner is inside
  `my_app_repo:transaction/1`, can raise `{kura_sandbox, overlapping_transactions}`.

## Testing Workers Directly

For unit testing worker logic without the job queue:

```erlang
test_worker_logic(_Config) ->
    Args = #{<<"to">> => <<"test@example.com">>, <<"subject">> => <<"Test">>},
    ?assertEqual(ok, my_email_worker:perform(Args)).
```

## Testing with Dependencies

```erlang
test_pipeline(_Config) ->
    {ok, Step1} = shigoto:insert(#{
        worker => extract_worker, args => #{}
    }),
    {ok, _Step2} = shigoto:insert(#{
        worker => transform_worker, args => #{},
        depends_on => [maps:get(id, Step1)]
    }),
    %% First drain executes Step1
    ok = shigoto:drain_queue(<<"default">>),
    %% Second drain executes Step2 (deps resolved)
    ok = shigoto:drain_queue(<<"default">>).
```

## Testing Batches

```erlang
test_batch_completion(_Config) ->
    {ok, Batch} = shigoto:new_batch(#{
        callback_worker => my_callback,
        callback_args => #{<<"report">> => 1}
    }),
    BatchId = maps:get(id, Batch),
    shigoto:insert(#{worker => my_worker, args => #{}, batch => BatchId}),
    shigoto:insert(#{worker => my_worker, args => #{}, batch => BatchId}),

    %% Drain executes both jobs + the callback
    ok = shigoto:drain_queue(<<"default">>),

    {ok, Final} = shigoto:get_batch(BatchId),
    ?assertEqual(<<"finished">>, maps:get(state, Final)).
```

## Testing Unique Jobs

```erlang
test_unique_prevents_duplicate(_Config) ->
    Opts = #{unique => #{keys => [worker, args]}},
    {ok, Job1} = shigoto:insert(
        #{worker => my_worker, args => #{<<"x">> => 1}}, Opts
    ),
    {ok, {conflict, Job2}} = shigoto:insert(
        #{worker => my_worker, args => #{<<"x">> => 1}}, Opts
    ),
    ?assertEqual(maps:get(id, Job1), maps:get(id, Job2)).
```

## Docker Compose for Tests

Use Docker Compose for PostgreSQL in CI and local testing:

```yaml
# docker-compose.yml
services:
  postgres:
    image: postgres:17
    environment:
      POSTGRES_USER: postgres
      POSTGRES_PASSWORD: root
      POSTGRES_DB: shigoto_test
    ports:
      - "5556:5432"
```
