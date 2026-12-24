# Shigoto 仕事

Background jobs for Erlang and Elixir, stored in the PostgreSQL you already run.

[![Hex.pm](https://img.shields.io/hexpm/v/shigoto.svg)](https://hex.pm/packages/shigoto)
[![Docs](https://img.shields.io/badge/hex-docs-blue.svg)](https://hexdocs.pm/shigoto)
[![CI](https://github.com/Taure/shigoto/actions/workflows/ci.yml/badge.svg)](https://github.com/Taure/shigoto/actions/workflows/ci.yml)
[![License](https://img.shields.io/hexpm/l/shigoto.svg)](https://github.com/Taure/shigoto/blob/main/LICENSE)

## What is Shigoto?

Shigoto is a job queue for OTP applications. Jobs are rows in PostgreSQL,
claimed with `FOR UPDATE SKIP LOCKED`, so every node with a database pool is a
worker and there is no Redis, broker or coordinator to operate. It fills the
role [Oban](https://github.com/oban-bg/oban) fills in Elixir.

```erlang
-module(welcome_email).
-behaviour(shigoto_worker).
-export([perform/1, queue/0, max_attempts/0]).

perform(#{~"user_id" := UserId}) ->
    my_mailer:send_welcome(UserId).

queue() -> ~"mailers".
max_attempts() -> 5.
```

Then, from your application code, run it now or at a time in UTC:

```erlang
{ok, _} = shigoto:insert(#{worker => welcome_email, args => #{~"user_id" => 42}}),
{ok, _} = shigoto:insert(#{
    worker => welcome_email,
    args => #{~"user_id" => 43},
    scheduled_at => {{2027, 1, 1}, {9, 0, 0}}
}).
```

## Quick start

1. Add the dependency. Shigoto creates and migrates its own tables when it
   starts, so there are no migration files to write.

   ```erlang
   {deps, [{shigoto, "~> 3.0"}]}.
   ```

2. Configure it in `sys.config`. Name a [kura](https://hex.pm/packages/kura)
   repo with `repo` (jobs then join its transactions), or any
   [minato](https://hex.pm/packages/minato) pool with `pool`. `workers` lists
   every module allowed to run.

   ```erlang
   {shigoto, [
       {repo, my_app_repo},
       {workers, [welcome_email, nightly_cleanup]},
       {queues, [{<<"default">>, 10}, {<<"mailers">>, 5}]},
       {cron, [{<<"cleanup">>, <<"0 3 * * *">>, nightly_cleanup, #{}}]}
   ]}
   ```

3. Start your release and insert a job. `shigoto:health()` reports the pool,
   job counts and queues.

The [Getting Started](https://hexdocs.pm/shigoto/getting-started.html) guide
covers Elixir, connection options, poolers and every setting.

## Why Shigoto

- **PostgreSQL only** - one database to back up and monitor. With kura, a job
  commits or rolls back with your own writes.
- **At-least-once, with retries** - backoff you can override, snooze,
  heartbeats, stale-job rescue, and shutdown that hands running jobs back
  without using an attempt.
- **Scheduling** - cron with time zones and catch-up after downtime, scheduled
  jobs, priorities, weighted and fair (per-tenant) queues, fanout queues.
- **Composition** - unique jobs with debounce and replace, batches with a
  callback, and `depends_on` chains that pass results to the next job.
- **Encryption at rest** - AES-256-GCM for args, meta and results, key
  rotation, and job rows treated as untrusted input.
- **Resilience** - per-worker rate limits, circuit breakers, local and
  cluster-wide concurrency limits, and load shedding, via
  [seki](https://github.com/Taure/seki).
- **Observable** - telemetry events, Prometheus metrics with
  [shigoto_metrics](https://github.com/Taure/shigoto_metrics), a live dashboard
  with [shigoto_board](https://github.com/Taure/shigoto_board), and OpenTelemetry
  with [opentelemetry_shigoto](https://github.com/Taure/opentelemetry_shigoto).

Tested on PostgreSQL 15 to 18 and behind PgBouncer in transaction mode. See
[Compatibility](https://hexdocs.pm/shigoto/compatibility.html) for supported
versions and what a version number promises.

## Guides

- [Getting Started](https://hexdocs.pm/shigoto/getting-started.html),
  [Workers](https://hexdocs.pm/shigoto/workers.html),
  [Cron](https://hexdocs.pm/shigoto/cron.html),
  [Unique Jobs](https://hexdocs.pm/shigoto/uniqueness.html)
- [Batches](https://hexdocs.pm/shigoto/batches.html),
  [Dependencies](https://hexdocs.pm/shigoto/dependencies.html),
  [Fanout Queues](https://hexdocs.pm/shigoto/fanout-queues.html),
  [Middleware](https://hexdocs.pm/shigoto/middleware.html),
  [Resilience](https://hexdocs.pm/shigoto/resilience.html)
- [Encryption](https://hexdocs.pm/shigoto/encryption.html),
  [Security](https://hexdocs.pm/shigoto/security.html),
  [Telemetry](https://hexdocs.pm/shigoto/telemetry.html),
  [Context Propagation](https://hexdocs.pm/shigoto/context-propagation.html),
  [Testing](https://hexdocs.pm/shigoto/testing.html)
- [Upgrading](https://hexdocs.pm/shigoto/upgrading.html),
  [Compatibility](https://hexdocs.pm/shigoto/compatibility.html),
  [Migrating from Oban](https://hexdocs.pm/shigoto/migrating-from-oban.html)

## License

MIT, see [LICENSE](https://github.com/Taure/shigoto/blob/main/LICENSE). Security reports: [SECURITY.md](https://github.com/Taure/shigoto/blob/main/SECURITY.md).
