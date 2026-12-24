# Migrating from Oban

For an Elixir team that knows [Oban](https://hexdocs.pm/oban) and is weighing
shigoto. The two share a design: jobs are PostgreSQL rows claimed with
`FOR UPDATE SKIP LOCKED`, retried with backoff, and run at least once. shigoto
is an Erlang library, so Elixir code calls it as `:shigoto` and passes maps
where Oban takes keyword lists and changesets.

## Concept map

| Oban | shigoto |
|------|---------|
| `use Oban.Worker` | `@behaviour :shigoto_worker` |
| `perform(%Oban.Job{args: args})` | `perform(args)`: the args map only |
| `:ok`, `{:ok, value}`, `{:error, reason}`, `{:snooze, seconds}` | The same four |
| `{:cancel, reason}` | No equivalent (see below) |
| `backoff(job)`, `timeout(job)` | `backoff(attempt, error)` in seconds, `timeout()` in milliseconds |
| `MyWorker.new(args) \|> Oban.insert()` | `:shigoto.insert(%{worker: MyWorker, args: args})` |
| `Oban.insert_all/1` | `:shigoto.insert_all/1` |
| `schedule_in:`, `scheduled_at:` | `scheduled_at:` as a UTC `{{y, m, d}, {h, mi, s}}` tuple |
| `priority: 0..9`, 0 first | `priority: -100..100`, higher first, default 0 |
| `queues: [mailers: 5]` | `queues: [{"mailers", 5}]` |
| `unique: [period: 60, fields: [:worker, :args]]` | `unique: %{period: 60, keys: [:worker, :args]}`, plus `debounce` |
| `Oban.Plugins.Cron` | `cron` setting, a time zone per entry |
| `Oban.Plugins.Pruner` | Built in: `prune_after_days` to the archive table, `archive_after_days` to deletion |
| `Oban.Plugins.Lifeline` | Built in: heartbeats and stale-job rescue (`heartbeat_interval`, `rescue_interval`) |
| `Oban.Notifier` | `notifier` (`LISTEN/NOTIFY`), with polling always running underneath |
| `Oban.pause_queue/1`, `resume_queue/1` | `:shigoto.pause_queue/1`, `resume_queue/1`, on the local node |
| `Oban.cancel_job/1`, `cancel_all_jobs/1` | `:shigoto.cancel/1`, `cancel_by/1` with a filter map |
| `Oban.retry_job/1`, `retry_all_jobs/1` | `:shigoto.retry/1`, `retry_by/1` with a filter map |
| `Oban.drain_queue/1` | `:shigoto.drain_queue/1` |
| `Oban.Testing` | `:shigoto.perform_job/2,3` and `:shigoto_testing` |
| `[:oban, :job, :start \| :stop \| :exception]` | `[:shigoto, :job, :start \| :stop \| :exception]` and [more](telemetry.md) |
| Oban Web | [shigoto_board](https://github.com/Taure/shigoto_board), mounted in a Nova app |
| `opentelemetry_oban` | [opentelemetry_shigoto](https://github.com/Taure/opentelemetry_shigoto) |
| Pro: Batch | `:shigoto.new_batch/1` and `batch:` on each job ([Batches](batches.md)) |
| Pro: Workflow | `depends_on:` with results passed on ([Dependencies](dependencies.md)) |
| Pro: Smart engine limits | `concurrency/0`, `global_concurrency/0`, `rate_limit/0` on the worker ([Resilience](resilience.md)) |
| Pro: partitioned queues | `fair_queues` and `partition_key:` |
| Pro: Encrypted | `encryption_key`, for every job ([Encryption](encryption.md)) |
| Pro: Recorded | `{:ok, value}` is stored; read it with `:shigoto.get_job/1` |

Batches, dependencies, rate and concurrency limits and encryption are part of
shigoto itself, under MIT. shigoto also has fanout queues (every node runs a
job), circuit breakers, CoDel load shedding and a middleware chain.

## Setup

Oban runs on your Ecto repo. shigoto runs on a
[minato](https://hex.pm/packages/minato) pool to the same database. Declare
the pool in minato's configuration: minato starts before shigoto, so the pool
is there when shigoto migrates its tables at boot.

```elixir
# mix.exs
{:shigoto, "~> 3.0"}

# config/runtime.exs
config :minato,
  pools: %{
    jobs: %{
      size: 10,
      connection: %{
        host: ~c"localhost",
        database: "my_app",
        user: "postgres",
        password: System.fetch_env!("PGPASSWORD")
      }
    }
  }

config :shigoto,
  pool: :jobs,
  workers: [MyApp.Mailer, MyApp.Cleanup],
  queues: [{"default", 10}, {"mailers", 5}]
```

minato takes `host` as a charlist and the other strings as binaries; its
[configuration guide](https://hexdocs.pm/minato/configuration.html) lists
every connection option.

`workers` is required: a job row naming a module outside it is never run.
shigoto creates and upgrades its own tables; there is no Ecto migration to
generate. Its defaults differ from Oban's: `max_attempts` is 3 (Oban: 20) and
a job times out after 5 minutes (Oban: never).

## Side by side

### Define a worker

```elixir
# Oban
defmodule MyApp.Mailer do
  use Oban.Worker, queue: :mailers, max_attempts: 5

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"user_id" => id}}), do: MyApp.Email.welcome(id)
end
```

```elixir
# shigoto
defmodule MyApp.Mailer do
  @behaviour :shigoto_worker

  @impl true
  def perform(%{"user_id" => id}), do: MyApp.Email.welcome(id)

  @impl true
  def queue, do: "mailers"

  @impl true
  def max_attempts, do: 5
end
```

Args keys come back as strings in both.

### Enqueue now and later

```elixir
# Oban
%{user_id: 42} |> MyApp.Mailer.new() |> Oban.insert()
%{user_id: 42} |> MyApp.Mailer.new(schedule_in: 3600) |> Oban.insert()
```

```elixir
# shigoto
:shigoto.insert(%{worker: MyApp.Mailer, args: %{"user_id" => 42}})

in_an_hour = NaiveDateTime.utc_now() |> NaiveDateTime.add(3600) |> NaiveDateTime.to_erl()
:shigoto.insert(%{worker: MyApp.Mailer, args: %{"user_id" => 42}, scheduled_at: in_an_hour})
```

`insert/1` also takes `queue`, `priority`, `max_attempts`, `tags`, `meta`,
`unique`, `batch` and `depends_on`.

### Unique jobs

```elixir
# Oban
use Oban.Worker, unique: [period: 300, fields: [:worker, :args]]
{:ok, %Oban.Job{conflict?: true}} = Oban.insert(job)
```

```elixir
# shigoto
@impl true
def unique, do: %{keys: [:worker, :args], period: 300}

# a duplicate answers
{:ok, {:conflict, existing}} = :shigoto.insert(%{worker: MyApp.Sync, args: %{"id" => 1}})
```

`replace` updates fields of the job already there and `debounce` pushes its
run time back on every duplicate. See [Unique Jobs](uniqueness.md).

### Cron

```elixir
# Oban
config :my_app, Oban,
  plugins: [{Oban.Plugins.Cron, crontab: [{"0 3 * * *", MyApp.Cleanup}], timezone: "Europe/Stockholm"}]
```

```elixir
# shigoto
config :shigoto,
  cron: [{"nightly_cleanup", "0 3 * * *", MyApp.Cleanup, %{}, %{timezone: "Europe/Stockholm"}}]
```

Each minute is scheduled once across the cluster, and a run missed in the last
hour is caught up after a restart. See [Cron](cron.md).

### Retries, backoff and snoozing

```elixir
# Oban
def backoff(%Oban.Job{attempt: attempt}), do: attempt * 30
def perform(_job), do: {:snooze, 60}
```

```elixir
# shigoto
@impl true
def backoff(attempt, _error), do: attempt * 30

@impl true
def perform(_args), do: {:snooze, 60}
```

A snooze gives the attempt back. Without `backoff/2` the delay is
`min(attempt^4 + jitter, 1800)` seconds.

### Cancel and retry from code

```elixir
# Oban
Oban.cancel_job(job_id)
Oban.retry_all_jobs(Ecto.Query.where(Oban.Job, worker: "MyApp.Mailer", state: "discarded"))
```

```elixir
# shigoto
:shigoto.cancel(job_id)
{:ok, count} = :shigoto.retry_by(%{worker: MyApp.Mailer, state: :discarded})
```

Cancelling a running job stops its process: at once on its own node, within
`heartbeat_interval` from another.

### Testing

```elixir
# Oban
use Oban.Testing, repo: MyApp.Repo
assert :ok = perform_job(MyApp.Mailer, %{user_id: 42})
assert_enqueued worker: MyApp.Mailer, args: %{user_id: 42}
```

```elixir
# shigoto, with config :shigoto, testing: :manual, testing_confirm_no_persistence: true
assert :ok = :shigoto.perform_job(MyApp.Mailer, %{"user_id" => 42})
:shigoto_testing.assert_enqueued(%{worker: MyApp.Mailer, args: %{"user_id" => 42}})
```

`manual` captures inserts in the calling process and `inline` runs them on
insert; both need the second key, so a testing mode cannot switch on in
production by itself. See [Testing](testing.md).

### Telemetry

```elixir
# Oban
:telemetry.attach("jobs", [:oban, :job, :stop], &MyApp.Metrics.handle/4, nil)
```

```elixir
# shigoto
:telemetry.attach("jobs", [:shigoto, :job, :stop], &MyApp.Metrics.handle/4, nil)
```

`stop` metadata carries `job_id`, `worker`, `queue`, `attempt`, `priority` and
`outcome`; `duration` is in native time units.
[shigoto_metrics](https://github.com/Taure/shigoto_metrics) turns the events
into Prometheus metrics.

## What shigoto does not have yet

- **Ecto transactions.** A job joins the transaction of a
  [kura](https://hex.pm/packages/kura) repo, not of an Ecto repo: shigoto uses
  its own connections. `:shigoto.transaction/1` makes several shigoto inserts
  atomic, but not atomic with your Ecto writes. There is no `Ecto.Multi`
  integration.
- **The job in `perform`.** A worker gets the args (and `deps_results`), not
  the id, attempt or meta. Middleware sees the whole job map.
- **`{:cancel, reason}`.** A worker cannot end its own job as cancelled; return
  `:ok` to stop it.
- **`schedule_in`.** Compute a `scheduled_at` tuple instead.
- **Unique on part of the args.** `keys` takes `worker`, `args` and `queue`;
  there is no `keys: [:id]` to compare some arg fields only.
- **Cluster-wide pause and scaling.** `pause_queue/1` pauses the queue on the
  node it is called on. There is no `scale_queue`; `remove_queue/1` and
  `add_queue/2` change a node's queues until it restarts.
- **Runtime cron.** Cron entries come from configuration; nothing like
  DynamicCron edits them at runtime.
- **Other databases and schema prefixes.** PostgreSQL only, no SQLite or MySQL
  engine, and no `prefix` option: the tables live in the connection's
  `search_path`. `instance` separates the locks and notifications of two
  installations in one database.
- **Elixir conveniences.** No `use` macro, `new/2` changeset or structured
  args. The board needs a Nova listener; there is no Phoenix plug.
- **Pro-only extras** such as chunks, relay (awaiting a job's result) and
  sub-workflows.

## Moving jobs over

The two keep separate tables, so they can run side by side. Point new inserts
at shigoto worker by worker, let Oban drain what it already holds, then remove
it. Workers are at-least-once in both, so idempotent Oban workers stay correct
when ported.
