-module(shigoto_worker).
-moduledoc """
Behaviour for Shigoto job workers. Implement `perform/1` to handle jobs.

The `perform/1` callback receives the job's args map and should return
`ok` on success or `{error, Reason}` on failure. Failed jobs are retried
with configurable backoff up to `max_attempts`.

## Workflow Context

Return `{ok, Result}` to store a JSON-encodable `Result` on the job. Any job
that lists this one in its `depends_on` can then read that value. Plain `ok`
stores a JSON `null`. Keep `Result` small (ids, status, a summary) — it is
copied into every dependent's `deps_results`, so large payloads fan out.

When a job has dependencies, its args map carries a `deps_results` key holding
the predecessors' results, keyed by predecessor job ID:

```erlang
perform(#{~"x" := X, deps_results := #{ParentId := ParentResult}}) ->
    ...
```

The map shape is `#{PredId :: integer() => Result :: term()}`. A predecessor
that returned plain `ok` (or was discarded/cancelled) contributes `null`. The
`deps_results` key is absent for jobs with no dependencies, so existing workers
are unaffected.

## Optional Callbacks

Workers can declare defaults via optional callbacks:

- `max_attempts/0` — Maximum retry attempts (default: 3)
- `queue/0` — Default queue name (default: `<<"default">>`)
- `priority/0` — Default priority, from -100 to 100 (default: 0)
- `timeout/0` — Execution timeout in ms (default: 300000 / 5 min)
- `unique/0` — Uniqueness constraints (see below)
- `tags/0` — Default tags for this worker
- `backoff/2` — Custom backoff strategy (attempt, error -> seconds)
- `rate_limit/0` — Per-worker rate limit config for seki
- `concurrency/0` — Max concurrent executions (local, per-node via seki bulkhead)
- `global_concurrency/0` — Max concurrent executions across all nodes (via PostgreSQL)
- `middleware/0` — Worker-specific middleware list
- `on_discard/2` — Called when a job is permanently discarded
- `circuit_breaker/0` — Per-worker circuit breaker config

These are used as defaults when inserting jobs. Per-insert options
in the params map always take precedence.

## Uniqueness

Implement `unique/0` to prevent duplicate jobs:

```erlang
unique() ->
    #{
        keys => [worker, args],     %% Fields to check (worker, args, queue)
        states => [available, executing, retryable],  %% States to check against
        period => 300               %% Seconds (or infinity)
    }.
```

## Rate Limiting

Implement `rate_limit/0` to limit job execution rate:

```erlang
rate_limit() ->
    #{
        limit => 100,           %% Max requests per window
        window => 60000,        %% Window in milliseconds
        algorithm => sliding_window  %% token_bucket | sliding_window | gcra | leaky_bucket
    }.
```

## Custom Backoff

Implement `backoff/2` to control retry delays:

```erlang
backoff(Attempt, _Error) ->
    min(Attempt * 10, 300).  %% Linear backoff, max 5 minutes
```

## Example

```erlang
-module(cleanup_worker).
-behaviour(shigoto_worker).
-export([perform/1, max_attempts/0, queue/0, timeout/0, unique/0]).

perform(#{<<"days">> := Days}) ->
    my_store:delete_older_than(Days),
    ok.

max_attempts() -> 5.
queue() -> <<"maintenance">>.
timeout() -> 60000. %% 1 minute
unique() -> #{keys => [worker, args], period => 300}.
```
""".

-doc """
Run a job with its args map. `ok` or `{ok, Result}` completes it, `{error, Reason}`
fails it (retried with backoff while attempts remain), and `{snooze, Seconds}`
reschedules it without counting as a failure. An exception is a failure.
""".
-callback perform(Args :: map()) ->
    ok | {ok, Result :: term()} | {error, term()} | {snooze, pos_integer()}.
-doc "Maximum attempts for the worker's jobs. Default `3`.".
-callback max_attempts() -> pos_integer().
-doc "Default queue name for the worker's jobs. Default `<<\"default\">>`.".
-callback queue() -> binary().
-doc "Default priority, from -100 to 100; higher is claimed first. Default `0`.".
-callback priority() -> -100..100.
-doc "Execution timeout in milliseconds. Default `300000`.".
-callback timeout() -> pos_integer().
-doc "Uniqueness constraints that keep duplicate jobs from being inserted.".
-callback unique() -> unique_opts().
-doc "Default tags for the worker's jobs. Default `[]`.".
-callback tags() -> [binary()].
-doc "Seconds to wait before retrying after a failed attempt. Default exponential.".
-callback backoff(Attempt :: pos_integer(), Error :: term()) -> pos_integer().
-doc "Per-worker rate limit, enforced through seki.".
-callback rate_limit() -> rate_limit_opts().
-doc "Max concurrent executions on one node, across all queues (seki bulkhead).".
-callback concurrency() -> pos_integer().
-doc "Max concurrent executions across all nodes, enforced through PostgreSQL.".
-callback global_concurrency() -> pos_integer().
-doc "Worker-specific middleware, run after the global middleware. Default `[]`.".
-callback middleware() -> [shigoto_middleware:middleware()].
-doc "Called with the job's args and its errors when the job is permanently discarded.".
-callback on_discard(Args :: map(), Errors :: [map()]) -> ok.
-doc "Per-worker circuit breaker thresholds.".
-callback circuit_breaker() -> circuit_breaker_opts().

-optional_callbacks([
    max_attempts/0,
    queue/0,
    priority/0,
    timeout/0,
    unique/0,
    tags/0,
    backoff/2,
    rate_limit/0,
    concurrency/0,
    global_concurrency/0,
    middleware/0,
    on_discard/2,
    circuit_breaker/0
]).

-doc "Options for `unique/0`; see [Uniqueness](uniqueness.md).".
-type unique_opts() :: #{
    keys => [worker | args | queue],
    states => [available | executing | retryable | completed | discarded | cancelled],
    period => pos_integer() | infinity,
    replace => [args | priority | max_attempts | scheduled_at],
    debounce => pos_integer() | undefined
}.

-doc "Options for `rate_limit/0`: at most `limit` executions per `window` milliseconds.".
-type rate_limit_opts() :: #{
    limit := pos_integer(),
    window := pos_integer(),
    algorithm => token_bucket | sliding_window | gcra | leaky_bucket,
    burst => pos_integer()
}.

-doc "Options for `circuit_breaker/0`; see [Resilience](resilience.md).".
-type circuit_breaker_opts() :: #{
    failure_threshold => 1..100,
    window_size => pos_integer(),
    wait_duration => pos_integer(),
    half_open_requests => pos_integer()
}.

-export_type([unique_opts/0, rate_limit_opts/0, circuit_breaker_opts/0]).
