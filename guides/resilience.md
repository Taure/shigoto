# Resilience

Shigoto integrates with [seki](https://github.com/Taure/seki) to provide
per-worker rate limiting, circuit breaking, bulkhead (concurrency limiting),
and system-level load shedding. All primitives are lazily initialized on
first use.

A worker's primitives are named `{shigoto_limiter, Worker}`,
`{shigoto_bulkhead, Worker}` and `{shigoto_breaker, Worker}`, so seki's own
functions work on them: `seki:state({shigoto_breaker, my_worker})`. Naming by
term needs seki 0.6 or later.

When seki is not running, a worker that declares one of these does not run
without it: see [Execution Pipeline](#execution-pipeline).

## Rate Limiting

Limit how fast a worker's jobs are executed. Seki provides four algorithms:
token bucket, sliding window, GCRA, and leaky bucket.

### Erlang

```erlang
-module(api_worker).
-behaviour(shigoto_worker).
-export([perform/1, rate_limit/0]).

perform(Args) -> call_external_api(Args).

rate_limit() ->
    #{
        limit => 100,              %% 100 requests
        window => 60000,           %% per minute
        algorithm => sliding_window %% or: token_bucket, gcra, leaky_bucket
    }.
```

### Elixir

```elixir
defmodule ApiWorker do
  @behaviour :shigoto_worker

  @impl true
  def perform(args), do: call_external_api(args)

  def rate_limit do
    %{limit: 100, window: 60_000, algorithm: :sliding_window}
  end
end
```

When the rate limit is hit, jobs are **snoozed** (not retried), preserving
the attempt count.

## Circuit Breaking

Every worker automatically gets a circuit breaker. When a worker fails
repeatedly (50% failure rate over 20 calls), the breaker opens and subsequent
jobs are snoozed for 10 seconds until the breaker transitions to half-open.

This prevents burning through retry attempts against a known-broken dependency.

The circuit breaker is configured with sensible defaults:
- Window: 20 calls (count-based)
- Failure threshold: 50%
- Wait duration: 30 seconds before half-open
- Half-open requests: 3

## Bulkhead (Concurrency Limiting)

Limit how many instances of a worker can execute concurrently across all queues
and nodes:

```erlang
-module(heavy_worker).
-behaviour(shigoto_worker).
-export([perform/1, concurrency/0]).

perform(Args) -> heavy_computation(Args).

concurrency() -> 5.  %% Max 5 concurrent executions
```

```elixir
defmodule HeavyWorker do
  @behaviour :shigoto_worker

  @impl true
  def perform(args), do: heavy_computation(args)

  def concurrency, do: 5
end
```

When the bulkhead is full, jobs are snoozed for 5 seconds.

## Load Shedding

System-level CoDel-based load shedding protects the entire job system from
overload. Enable via configuration:

```erlang
{shigoto, [
    {load_shedding, #{
        target => 5,           %% CoDel target sojourn time (ms)
        interval => 100,       %% CoDel interval (ms)
        max_in_flight => 1000  %% Max concurrent jobs system-wide
    }}
]}
```

Low-priority jobs are shed first. Shigoto maps job priorities to seki levels:

Priorities run from -100 to 100.

| Job Priority | Seki Level | Behavior |
|-------------|-----------|----------|
| >= 10 | 0 (critical) | Last to be shed |
| 5-9 | 1 (high) | |
| 0-4 | 2 (normal) | |
| < 0 | 3 (low) | First to be shed |

## Execution Pipeline

The full resilience pipeline for each job:

```
1. Rate limit check (per-worker)
2. Global concurrency check (per-worker, across nodes)
3. Bulkhead check (per-worker concurrency)
4. Circuit breaker check (per-worker health)
5. Load shedding check (system-level)
6. Global middleware chain
7. Worker middleware chain
8. Worker:perform/1
```

Any check that fails results in a **snooze** — the job is rescheduled without
counting as a failure attempt.

A check that cannot be made is treated as a check that failed. If a gate
raises, or the global concurrency check cannot take its advisory lock within
`advisory_lock_timeout`, the job is snoozed for 5 seconds,
`shigoto_resilience_gate_failed` is logged and
`[shigoto, resilience, gate_failed]` is emitted with the `gate` and a `reason`.
No gate admits a job it could not check.

Such a snooze is written to the job's `errors`, as an entry with the reason and
`snoozed`, and it does not go on for ever. After `unrunnable_snooze_limit` of
them in a row (20 by default, about 100 seconds) the next gate failure fails
the attempt with `{gate_failed, Gate, Reason}`: the job backs off, is retried,
and is discarded at `max_attempts` if the gate never answers. A snooze from a
gate that did answer (rate limit reached, breaker open, bulkhead full, load
shed) is not counted and has no limit.

That includes seki not running (stopped on its own, or a queue drained with
`shigoto:drain_queue/1,2` in a node where it was never started): a worker
that declares `rate_limit/0`, `concurrency/0` or `circuit_breaker/0` is
snoozed with the reason `seki_not_running` instead of running without its
gates. A worker that declares none of them is not affected.
