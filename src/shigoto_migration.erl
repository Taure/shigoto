-module(shigoto_migration).
-moduledoc ~"""
Database migrations for Shigoto tables. Call `up/1` with a minato pool name
to create or update the jobs and cron tables.

Migrations are idempotent and safe to run multiple times.
""".

-include_lib("kernel/include/logger.hrl").

-export([up/1, down/1, schema_version/0]).

-define(LOCK_ID, 839274630).
%% The newest vN_statements/0. A CT case fails when a version is added without
%% raising this.
-define(SCHEMA_VERSION, 8).
-define(CLAIM_ORDER_INDEX, ~"shigoto_jobs_claim_order_idx").
%% The first `server_version_num` that is given version 8's index: PostgreSQL
%% 18 skips the jobs in it that are not due yet, an older server reads past
%% every one of them.
-define(SKIPS_FROM, 180000).
%% The indexes version 7 builds, which an operator may have built first.
-define(BUILT_INDEXES, [
    ~"shigoto_jobs_claimable_idx", ~"shigoto_jobs_waiting_on_idx", ~"shigoto_batches_active_idx"
]).

-doc """
Create or update the shigoto tables.

Runs in one transaction that first takes an advisory lock, so nodes booting at
the same time migrate one after the other rather than racing on
`CREATE ... IF NOT EXISTS`. The lock is waited for at most
`shigoto_config:advisory_lock_timeout/0` (`{error, lock_timeout}` after that,
which the boot and `m:shigoto_migrator` retry), since any session in the
database can hold it. The last statement records the schema version as
the comment on `shigoto_jobs` (`shigoto 8`), replacing any comment set there.
A schema that already records this version or a newer one (written by a newer
shigoto during a rolling deploy; before PostgreSQL 18, version 7 or a newer
one) is left alone, from PostgreSQL 18 on only with a relation named
`shigoto_jobs_claim_order_idx` in it: no DDL runs and no table lock is taken,
so a running system is not blocked. A comment that is not `shigoto <N>`
(with `N` a positive number of at most 9 digits) counts as no version, and is
overwritten. A schema with no comment at all that already has what the newest
versions add (the `on_dependency_failure` column and, on PostgreSQL 18 or later,
a valid `shigoto_jobs_claim_order_idx`) is also current: `up/1` logs
`shigoto_schema_unstamped` once and answers `ok` without DDL, so a role that may
only read and write rows can run it. Run `up/1` once as the table owner to
record the version. A schema with no comment that lacks one of them is migrated
like any older one, which takes the table owner; one migrated by shigoto 1.9.x
is such a schema.

Version 8 adds one partial index, on PostgreSQL 18 and later only, in the order
`shigoto_repo:claim_jobs/3` takes jobs and over the jobs it can take:

```sql
CREATE INDEX shigoto_jobs_claim_order_idx
  ON shigoto_jobs (queue, priority DESC, scheduled_at, id)
  WHERE state IN ('available', 'retryable') AND depends_on = '{}'
```

A claim then reads the first due jobs of its queue from the index. Without it
every claim reads and sorts all the due jobs of the queue, which is what takes
time with many thousands of them waiting: about 50 ms a claim with 100 000 due
jobs, under 1 ms with the index. It is built like the indexes of version 7
below, with `shigoto_jobs` locked for one read of the whole table, and can be
built first in the same way:

```sql
CREATE INDEX CONCURRENTLY IF NOT EXISTS shigoto_jobs_claim_order_idx
  ON shigoto_jobs (queue, priority DESC, scheduled_at, id)
  WHERE state IN ('available', 'retryable') AND depends_on = '{}';
```

Run it as the owner of the tables, in a session whose `search_path` is the
application's (`SHOW search_path` as the application's role), so that it lands
on the application's `shigoto_jobs`.

Nothing but the index changes, so nodes on version 7 keep working against a
version 8 schema and claim through the index as well. For the same reason an
index of that name that claims cannot use (a concurrent build that failed, or
a relation of that name that is not an index on `shigoto_jobs`) does not stop
the migration: it logs `shigoto_claim_index_unusable` with what the relation
is and who owns it, and records the version. A failed build may still be
written to on every insert: drop it and build it again.

Before PostgreSQL 18 the migration does not build the index, and a schema at
version 7 is current there: nothing runs and nothing is locked. The index has a
cost on those servers. Jobs that are not due yet are in it too, and a claim that
finds fewer due jobs than it asks for, which is every claim of a queue that
keeps up, reads past each of them: about 6 ms for every 100 000, against 0.2 ms
without the index. PostgreSQL 18 skips them. An operator whose queues fall far
behind and hold few jobs for later can still build it with the statement above:
the migration leaves it in place and claims use it.

On PostgreSQL 18 a schema without the index is not current, whatever version
it records, so the first boot after a database moves to 18 builds it, with
`shigoto_jobs` locked. Build it with the `CREATE INDEX CONCURRENTLY` statement
above before that boot to avoid the lock. A node whose role does not own the
tables has its queues held back until the index is there.

Version 7 adds three partial indexes, drops the claim index the first of them
replaces, and adds the nullable `shigoto_jobs.on_dependency_failure` column.
What each statement holds, all of it inside the one transaction that already
has `shigoto_jobs` in ACCESS EXCLUSIVE mode (below), so until it commits no
node claims or inserts:

| Statement | Lock | Work |
|---|---|---|
| `CREATE INDEX shigoto_jobs_claimable_idx ON shigoto_jobs (queue, scheduled_at) WHERE state IN ('available', 'retryable')` | SHARE on `shigoto_jobs` | reads the whole table, indexes the waiting rows |
| `DROP INDEX shigoto_jobs_queue_state_idx` | ACCESS EXCLUSIVE on `shigoto_jobs` | catalog only |
| `ALTER TABLE shigoto_jobs ADD COLUMN on_dependency_failure TEXT` | ACCESS EXCLUSIVE on `shigoto_jobs` | catalog only, no rewrite |
| `CREATE INDEX shigoto_jobs_waiting_on_idx ON shigoto_jobs (id) WHERE depends_on <> '{}' AND state IN ('available', 'retryable')` | SHARE on `shigoto_jobs` | reads the whole table again |
| `CREATE INDEX shigoto_batches_active_idx ON shigoto_batches (id) WHERE state = 'active'` | SHARE on `shigoto_batches` | reads that table; batch counts wait, jobs do not |

The two reads of `shigoto_jobs` are what takes time: on a table of many
millions of rows, minutes during which every node waits. To migrate such a
table without that, build the three indexes first, outside any transaction, as
the table owner:

```sql
CREATE INDEX CONCURRENTLY IF NOT EXISTS shigoto_jobs_claimable_idx
  ON shigoto_jobs (queue, scheduled_at) WHERE state IN ('available', 'retryable');
CREATE INDEX CONCURRENTLY IF NOT EXISTS shigoto_jobs_waiting_on_idx
  ON shigoto_jobs (id) WHERE depends_on <> '{}' AND state IN ('available', 'retryable');
CREATE INDEX CONCURRENTLY IF NOT EXISTS shigoto_batches_active_idx
  ON shigoto_batches (id) WHERE state = 'active';
```

A concurrent build takes SHARE UPDATE EXCLUSIVE, which claims and inserts do
not wait for. The migration then finds the indexes, builds nothing, and holds
its lock only for the catalog changes.

A concurrent build that fails or is cancelled leaves its index behind, marked
invalid: it has the name and is never used. The migration looks for that before
it changes anything. With one of the three invalid it logs
`shigoto_migration_invalid_index`, answers `{error, {invalid_index, Names}}`
and leaves the schema as it was, old claim index included, so nodes on the
previous version keep claiming as before. `DROP INDEX CONCURRENTLY` the index,
build it again, and the next retry migrates. (It does not rebuild the index
itself: whoever built it concurrently chose not to hold the table lock for a
build.)

Nodes still on the previous version keep working against a version 7 schema.
This version's statements also run against a version 6 one, where the only
thing refused is inserting a job that sets `on_dependency_failure`.

Otherwise it first locks the existing shigoto tables (`shigoto_jobs`,
`shigoto_jobs_archive`, `shigoto_cron`) in ACCESS EXCLUSIVE mode in one
statement, then runs every statement in order. Every lock wait is bounded at
500 ms (`lock_timeout`). A queued ACCESS EXCLUSIVE request makes new claims and
inserts wait behind it, so the bound is also the longest a migration stalls
them; short transactions that keep writing to the tables finish within it, and
the migration gets its locks. Taking every table at once means it never holds
one table while it waits on another. When a long transaction (a slow reader, an
open batch) keeps a table past the bound, the migration rolls back and answers
`{error, lock_timeout}`: retry it, or run migrations from one node at a quiet
moment. The boot retries and `m:shigoto_migrator` retry it for you.

A role that does not own `shigoto_jobs` cannot change the schema. `up/1`
answers `{error, not_owner}` for it before it takes any lock: anyone with
`UPDATE` on a table gets its lock, and the wait for it would hold every claim
and insert back while it lasted, on every retry.

Stops at the first statement that fails, rolls back, and answers
`{error, Reason}` (a server error cut down by `shigoto_db:reduced/1`). A
database that does not exist yet, or a role that may not create tables, is an
error here rather than a node that boots with no tables. Called inside an open
shigoto or kura transaction it answers `{error, in_transaction}` and does
nothing, since the lock and the DDL would join the caller's transaction.
""".
-spec up(atom()) -> ok | {error, term()}.
up(Pool) ->
    case shigoto_db:transaction_open(Pool) of
        true ->
            {error, in_transaction};
        false ->
            case shigoto_db:query(Pool, ~"SELECT 1", []) of
                {error, Reason} -> {error, shigoto_db:reduced(Reason)};
                #{} -> locked(Pool)
            end
    end.

locked(Pool) ->
    try
        Channel = shigoto_config:notify_channel(),
        shigoto_db:transaction(Pool, fun() ->
            %% The advisory lock first: lock_timeout would also cut short the
            %% wait for another node's migration.
            answered(shigoto_lock:acquire_xact(Pool, [?LOCK_ID])),
            answered(shigoto_db:query(Pool, ~"SET LOCAL lock_timeout = '500ms'", [])),
            case current(Pool) of
                true ->
                    ok;
                false ->
                    owned(Pool),
                    lock_tables(Pool),
                    built_or_missing(Pool),
                    answered(
                        run(
                            Pool,
                            v1_statements() ++ v2_statements() ++ v3_statements() ++
                                v4_statements() ++ v5_statements() ++ v6_statements() ++
                                v7_statements() ++ v8_statements() ++ [version_statement()]
                        )
                    ),
                    claim_index_checked(Pool)
            end,
            announced_on(Pool, Channel)
        end)
    catch
        error:{shigoto_config, {invalid, _Setting, _Value}} = Invalid -> {error, Invalid};
        throw:{?MODULE, lock_timeout} -> {error, lock_timeout};
        throw:{?MODULE, {pgsql_error, #{code := ~"55P03"}}} -> {error, lock_timeout};
        throw:{?MODULE, {invalid_index, _} = Invalid} -> {error, Invalid};
        throw:{?MODULE, Reason} -> {error, shigoto_db:reduced(Reason)};
        error:{shigoto_db, Reason} -> {error, Reason}
    end.

-doc false.
-spec schema_version() -> pos_integer().
schema_version() ->
    ?SCHEMA_VERSION.

version_statement() ->
    iolist_to_binary([
        ~"COMMENT ON TABLE shigoto_jobs IS 'shigoto ", integer_to_binary(?SCHEMA_VERSION), ~"'"
    ]).

current(Pool) ->
    SQL =
        ~"""
        SELECT obj_description(c.oid, 'pg_class') AS version,
               current_setting('server_version_num')::int AS server,
               EXISTS (
                   SELECT 1 FROM pg_class i
                   WHERE i.relname = $1 AND i.relnamespace = n.oid
               ) AS indexed
        FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
        WHERE c.relname = 'shigoto_jobs' AND n.nspname = current_schema()
        """,
    case shigoto_db:query(Pool, SQL, [?CLAIM_ORDER_INDEX]) of
        #{rows := [#{version := Version, server := Server, indexed := Indexed}]} when
            is_binary(Version), is_integer(Server), is_boolean(Indexed)
        ->
            recorded(Version) >= needed(Server) andalso (Indexed orelse Server < ?SKIPS_FROM);
        #{rows := [#{version := _Null}]} ->
            unstamped(Pool);
        #{rows := []} ->
            false;
        {error, Reason} ->
            throw({?MODULE, Reason})
    end.

%% From PostgreSQL 18 on a schema without the claim order index is not
%% current, whatever version it records: one that recorded its version on an
%% older server, which built no index, is given it at the first migration on
%% 18. Any relation of that name counts, so one that took the name is
%% reported once by that migration and not migrated again at every boot.
%% This outlives needed/1's first clause.
%%
%% Version 8 is nothing on a server before PostgreSQL 18, so version 7 is
%% current there and a node whose role may only read and write rows starts
%% without anyone having migrated. Only while 8 is the newest: with a version
%% 9 the clause answers nothing, so that version runs on every server.
-spec needed(integer()) -> pos_integer().
needed(Server) when Server < ?SKIPS_FROM, ?SCHEMA_VERSION =:= 8 -> 7;
needed(_Server) -> ?SCHEMA_VERSION.

%% A schema whose version comment was removed has none. When it already has
%% what the newest versions add it is current: a DML-only role could not record
%% the version anyway, and would otherwise never get past boot. Version 7 is
%% known by its column, not by its indexes, which may have been built by hand
%% ahead of the migration. Version 8 is only an index, so with the column in
%% place that index, valid, is all of it, and before PostgreSQL 18 nothing is.
unstamped(Pool) ->
    SQL =
        ~"""
        SELECT EXISTS (
            SELECT 1 FROM information_schema.columns
            WHERE table_schema = current_schema() AND table_name = 'shigoto_jobs'
            AND column_name = 'on_dependency_failure'
        ) AND (
            current_setting('server_version_num')::int < $2::int
            OR EXISTS (
                SELECT 1
                FROM pg_index i
                JOIN pg_class c ON c.oid = i.indexrelid
                JOIN pg_namespace n ON n.oid = c.relnamespace
                JOIN pg_class t ON t.oid = i.indrelid
                WHERE n.nspname = current_schema() AND c.relname = $1 AND i.indisvalid
                AND t.relname = 'shigoto_jobs' AND t.relnamespace = n.oid
            )
        ) AS found
        """,
    case shigoto_db:query(Pool, SQL, [?CLAIM_ORDER_INDEX, ?SKIPS_FROM]) of
        #{rows := [#{found := true}]} ->
            warn_unstamped_once(Pool),
            true;
        #{rows := [#{found := _}]} ->
            false;
        {error, Reason} ->
            throw({?MODULE, Reason})
    end.

warn_unstamped_once(Pool) ->
    case persistent_term:get({?MODULE, unstamped_warned}, false) of
        true ->
            ok;
        false ->
            persistent_term:put({?MODULE, unstamped_warned}, true),
            ?LOG_WARNING(#{
                msg => ~"shigoto_schema_unstamped",
                pool => Pool,
                action =>
                    ~"run shigoto_migration:up/1 once as the table owner to record the version"
            })
    end.

%% At most 9 digits: a longer number is not a version this code wrote.
recorded(<<"shigoto ", Number/binary>>) ->
    case re:run(Number, ~"^[1-9][0-9]{0,8}$", [dollar_endonly, {capture, none}]) of
        match -> binary_to_integer(Number);
        nomatch -> 0
    end;
recorded(_Comment) ->
    0.

%% Only the owner of the tables can change them. Anyone with UPDATE on a table
%% gets its ACCESS EXCLUSIVE lock, though, and would hold every claim and
%% insert behind the wait for it before the first statement refused them. So a
%% role that is not the owner is turned away first, without a lock. A fresh
%% database has no table to own yet; there the first CREATE answers for it.
owned(Pool) ->
    SQL =
        ~"""
        SELECT pg_has_role(current_user, c.relowner, 'USAGE') AS owner
        FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
        WHERE c.relname = 'shigoto_jobs' AND n.nspname = current_schema()
        """,
    case shigoto_db:query(Pool, SQL, []) of
        #{rows := [#{owner := false}]} -> throw({?MODULE, not_owner});
        #{rows := _OwnerOrNoTable} -> ok;
        {error, Reason} -> throw({?MODULE, Reason})
    end.

%% Take every table lock the DDL needs in one statement, so the first ALTER
%% never holds shigoto_jobs while a later one waits on another table with every
%% claim queued behind it. Waiting (bounded by lock_timeout) rather than NOWAIT:
%% NOWAIT fails whenever any short write transaction is open, which under steady
%% writes is nearly always. A fresh database has no tables to lock.
lock_tables(Pool) ->
    SQL =
        ~"""
        SELECT t AS name
        FROM unnest(ARRAY['shigoto_jobs', 'shigoto_jobs_archive', 'shigoto_cron']) AS t
        WHERE to_regclass(t) IS NOT NULL
        """,
    case shigoto_db:query(Pool, SQL, []) of
        #{rows := Rows} ->
            case [Name || #{name := Name} <- Rows, is_binary(Name)] of
                [] -> ok;
                Tables -> answered(shigoto_db:query(Pool, lock_statement(Tables), []))
            end;
        {error, Reason} ->
            throw({?MODULE, Reason})
    end.

%% `CREATE INDEX IF NOT EXISTS` is satisfied by the name alone. An index left
%% behind by a concurrent build that failed has the name and is never used, so
%% building on it would drop the index claims use and leave them a table scan.
%% Read with the table locked: a concurrent build still running holds a lock
%% the migration waits for, so an index that is invalid here is one whose build
%% failed (on `shigoto_batches`, which is not locked, possibly one still running).
built_or_missing(Pool) ->
    SQL =
        ~"""
        SELECT c.relname::text AS name
        FROM pg_index i
        JOIN pg_class c ON c.oid = i.indexrelid
        JOIN pg_namespace n ON n.oid = c.relnamespace
        WHERE n.nspname = current_schema() AND c.relname = ANY($1::text[])
        AND NOT i.indisvalid
        ORDER BY c.relname
        """,
    case shigoto_db:query(Pool, SQL, [?BUILT_INDEXES]) of
        #{rows := []} ->
            ok;
        #{rows := Rows} ->
            Invalid = [Name || #{name := Name} <- Rows],
            ?LOG_ERROR(#{
                msg => ~"shigoto_migration_invalid_index",
                pool => Pool,
                indexes => Invalid,
                action =>
                    ~"DROP INDEX CONCURRENTLY each one, build it again with CREATE INDEX CONCURRENTLY, then run the migration"
            }),
            throw({?MODULE, {invalid_index, Invalid}});
        {error, Reason} ->
            throw({?MODULE, Reason})
    end.

%% Version 8 drops nothing, so an index of that name that claims cannot use
%% costs speed, not correctness: it is reported, not refused. It may be a
%% failed concurrent build, or another relation that took the name, which
%% `CREATE INDEX IF NOT EXISTS` takes for the index. Before PostgreSQL 18 the
%% index is not built, and its absence is nothing to report.
claim_index_checked(Pool) ->
    SQL =
        ~"""
        SELECT c.relkind::text AS kind, pg_get_userbyid(c.relowner) AS owner,
               COALESCE(i.indisvalid AND t.relname = 'shigoto_jobs' AND t.relnamespace = n.oid, false)
                 AS usable
        FROM pg_class c
        JOIN pg_namespace n ON n.oid = c.relnamespace
        LEFT JOIN pg_index i ON i.indexrelid = c.oid
        LEFT JOIN pg_class t ON t.oid = i.indrelid
        WHERE n.nspname = current_schema() AND c.relname = $1
        """,
    case shigoto_db:query(Pool, SQL, [?CLAIM_ORDER_INDEX]) of
        #{rows := [#{usable := false, kind := Kind, owner := Owner}]} ->
            ?LOG_WARNING(#{
                msg => ~"shigoto_claim_index_unusable",
                pool => Pool,
                name => ?CLAIM_ORDER_INDEX,
                kind => Kind,
                owner => Owner,
                action =>
                    ~"drop it (its owner can), then build the index with CREATE INDEX CONCURRENTLY; claims run without it until then"
            });
        #{rows := _UsableOrMissing} ->
            ok;
        {error, Reason} ->
            throw({?MODULE, Reason})
    end.

-spec lock_statement([binary(), ...]) -> binary().
lock_statement([First | Rest]) ->
    iolist_to_binary([
        ~"LOCK TABLE ",
        First,
        [[~", ", Table] || Table <- Rest],
        ~" IN ACCESS EXCLUSIVE MODE"
    ]).

%% The trigger function announces inserts on one channel, written into its
%% body. It is the default channel unless an `instance` is configured, and is
%% replaced here when the configured channel is another one. That is not part
%% of a schema version because it follows configuration: it is checked on every
%% `up/1` with one catalog read, and replacing a function takes no table lock.
%% Only the function's owner can replace it.
announced_on(Pool, Channel) ->
    SQL =
        ~"""
        SELECT p.prosrc AS source
        FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE p.proname = 'shigoto_notify_insert' AND n.nspname = current_schema()
        """,
    case shigoto_db:query(Pool, SQL, []) of
        #{rows := [#{source := Source}]} when is_binary(Source) ->
            case binary:match(Source, <<"'", Channel/binary, "'">>) of
                nomatch -> answered(shigoto_db:query(Pool, notify_function(Channel), []));
                _Found -> ok
            end;
        #{rows := _NoFunction} ->
            ok;
        {error, Reason} ->
            throw({?MODULE, Reason})
    end.

%% `Channel` is `shigoto_config:notify_channel/0`, which raises unless its
%% instance part is lower-case letters, digits and `_`.
-spec notify_function(binary()) -> binary().
notify_function(Channel) ->
    iolist_to_binary([
        ~"CREATE OR REPLACE FUNCTION shigoto_notify_insert() RETURNS trigger AS $$\n",
        ~"BEGIN\n",
        ~"  PERFORM pg_notify('",
        Channel,
        ~"', NEW.queue);\n",
        ~"  RETURN NEW;\n",
        ~"END;\n",
        ~"$$ LANGUAGE plpgsql"
    ]).

answered({error, Reason}) -> throw({?MODULE, Reason});
answered(_Ran) -> ok.

run(_Pool, []) ->
    ok;
run(Pool, [SQL | Rest]) ->
    case shigoto_db:query(Pool, SQL, []) of
        {error, Reason} -> {error, Reason};
        #{} -> run(Pool, Rest)
    end.

-doc "Drop the shigoto tables.".
-spec down(atom()) -> ok | {error, term()}.
down(Pool) ->
    _ = shigoto_db:query(
        Pool, ~"DROP TRIGGER IF EXISTS shigoto_jobs_insert_trigger ON shigoto_jobs", []
    ),
    _ = shigoto_db:query(Pool, ~"DROP FUNCTION IF EXISTS shigoto_notify_insert", []),
    _ = shigoto_db:query(Pool, ~"DROP TABLE IF EXISTS shigoto_jobs_archive", []),
    _ = shigoto_db:query(Pool, ~"DROP TABLE IF EXISTS shigoto_batches CASCADE", []),
    _ = shigoto_db:query(Pool, ~"DROP TABLE IF EXISTS shigoto_cron", []),
    _ = shigoto_db:query(Pool, ~"DROP TABLE IF EXISTS shigoto_jobs", []),
    ok.

%%----------------------------------------------------------------------
%% Migration versions
%%----------------------------------------------------------------------

v1_statements() ->
    [
        ~"""
        CREATE TABLE IF NOT EXISTS shigoto_jobs (
          id BIGSERIAL PRIMARY KEY,
          queue TEXT NOT NULL DEFAULT 'default',
          worker TEXT NOT NULL,
          args JSONB NOT NULL DEFAULT '{}',
          state TEXT NOT NULL DEFAULT 'available',
          priority INTEGER NOT NULL DEFAULT 0,
          attempt INTEGER NOT NULL DEFAULT 0,
          max_attempts INTEGER NOT NULL DEFAULT 3,
          scheduled_at TIMESTAMPTZ NOT NULL DEFAULT now(),
          attempted_at TIMESTAMPTZ,
          completed_at TIMESTAMPTZ,
          discarded_at TIMESTAMPTZ,
          inserted_at TIMESTAMPTZ NOT NULL DEFAULT now(),
          errors JSONB NOT NULL DEFAULT '[]',
          meta JSONB NOT NULL DEFAULT '{}'
        )
        """,
        ~"""
        CREATE INDEX IF NOT EXISTS shigoto_jobs_state_idx
        ON shigoto_jobs (state)
        """,
        ~"""
        CREATE TABLE IF NOT EXISTS shigoto_cron (
          name TEXT PRIMARY KEY,
          worker TEXT NOT NULL,
          args JSONB NOT NULL DEFAULT '{}',
          schedule TEXT NOT NULL,
          queue TEXT NOT NULL DEFAULT 'default',
          priority INTEGER NOT NULL DEFAULT 0,
          max_attempts INTEGER NOT NULL DEFAULT 3,
          last_scheduled_at TIMESTAMPTZ,
          inserted_at TIMESTAMPTZ NOT NULL DEFAULT now()
        )
        """
    ].

v2_statements() ->
    [
        ~"ALTER TABLE shigoto_jobs ADD COLUMN IF NOT EXISTS unique_key TEXT",
        ~"""
        CREATE INDEX IF NOT EXISTS shigoto_jobs_unique_key_idx
        ON shigoto_jobs (unique_key)
        WHERE unique_key IS NOT NULL
        """
    ].

v3_statements() ->
    [
        notify_function(~"shigoto_jobs_insert"),
        <<
            "DO $$ BEGIN\n"
            "  IF NOT EXISTS (\n"
            "    SELECT 1 FROM pg_trigger WHERE tgname = 'shigoto_jobs_insert_trigger'\n"
            "  ) THEN\n"
            "    CREATE TRIGGER shigoto_jobs_insert_trigger\n"
            "    AFTER INSERT ON shigoto_jobs\n"
            "    FOR EACH ROW EXECUTE FUNCTION shigoto_notify_insert();\n"
            "  END IF;\n"
            "END $$"
        >>
    ].

v4_statements() ->
    [
        ~"ALTER TABLE shigoto_jobs ADD COLUMN IF NOT EXISTS tags TEXT[] NOT NULL DEFAULT '{}'",
        ~"CREATE INDEX IF NOT EXISTS shigoto_jobs_tags_idx ON shigoto_jobs USING GIN (tags)",
        ~"ALTER TABLE shigoto_jobs ADD COLUMN IF NOT EXISTS progress INTEGER NOT NULL DEFAULT 0",
        ~"ALTER TABLE shigoto_jobs ADD COLUMN IF NOT EXISTS batch_id BIGINT",
        ~"ALTER TABLE shigoto_jobs ADD COLUMN IF NOT EXISTS cancelled_at TIMESTAMPTZ",
        ~"ALTER TABLE shigoto_jobs ADD COLUMN IF NOT EXISTS heartbeat_at TIMESTAMPTZ",
        <<
            "CREATE TABLE IF NOT EXISTS shigoto_batches (\n"
            "  id BIGSERIAL PRIMARY KEY,\n"
            "  callback_worker TEXT,\n"
            "  callback_args JSONB NOT NULL DEFAULT '{}',\n"
            "  total_jobs INTEGER NOT NULL DEFAULT 0,\n"
            "  completed_jobs INTEGER NOT NULL DEFAULT 0,\n"
            "  discarded_jobs INTEGER NOT NULL DEFAULT 0,\n"
            "  state TEXT NOT NULL DEFAULT 'active',\n"
            "  inserted_at TIMESTAMPTZ NOT NULL DEFAULT now(),\n"
            "  completed_at TIMESTAMPTZ\n"
            ")"
        >>,
        ~"CREATE INDEX IF NOT EXISTS shigoto_jobs_batch_id_idx ON shigoto_jobs (batch_id) WHERE batch_id IS NOT NULL"
    ].

v5_statements() ->
    [
        %% Partitioned queues
        ~"ALTER TABLE shigoto_jobs ADD COLUMN IF NOT EXISTS partition_key TEXT",
        ~"CREATE INDEX IF NOT EXISTS shigoto_jobs_partition_idx ON shigoto_jobs (queue, partition_key, state, scheduled_at) WHERE state = 'available' AND partition_key IS NOT NULL",
        %% Job dependencies
        ~"ALTER TABLE shigoto_jobs ADD COLUMN IF NOT EXISTS depends_on BIGINT[] NOT NULL DEFAULT '{}'",
        ~"CREATE INDEX IF NOT EXISTS shigoto_jobs_depends_on_idx ON shigoto_jobs USING GIN (depends_on) WHERE depends_on != '{}'",
        %% Archive table (same schema as jobs)
        <<
            "CREATE TABLE IF NOT EXISTS shigoto_jobs_archive (\n"
            "  id BIGINT PRIMARY KEY,\n"
            "  queue TEXT NOT NULL,\n"
            "  worker TEXT NOT NULL,\n"
            "  args JSONB NOT NULL DEFAULT '{}',\n"
            "  state TEXT NOT NULL,\n"
            "  priority INTEGER NOT NULL DEFAULT 0,\n"
            "  attempt INTEGER NOT NULL DEFAULT 0,\n"
            "  max_attempts INTEGER NOT NULL DEFAULT 3,\n"
            "  scheduled_at TIMESTAMPTZ NOT NULL,\n"
            "  attempted_at TIMESTAMPTZ,\n"
            "  completed_at TIMESTAMPTZ,\n"
            "  discarded_at TIMESTAMPTZ,\n"
            "  cancelled_at TIMESTAMPTZ,\n"
            "  inserted_at TIMESTAMPTZ NOT NULL,\n"
            "  errors JSONB NOT NULL DEFAULT '[]',\n"
            "  meta JSONB NOT NULL DEFAULT '{}',\n"
            "  unique_key TEXT,\n"
            "  tags TEXT[] NOT NULL DEFAULT '{}',\n"
            "  progress INTEGER NOT NULL DEFAULT 0,\n"
            "  batch_id BIGINT,\n"
            "  heartbeat_at TIMESTAMPTZ,\n"
            "  partition_key TEXT,\n"
            "  depends_on BIGINT[] NOT NULL DEFAULT '{}',\n"
            "  archived_at TIMESTAMPTZ NOT NULL DEFAULT now()\n"
            ")"
        >>,
        ~"CREATE INDEX IF NOT EXISTS shigoto_jobs_archive_worker_idx ON shigoto_jobs_archive (worker)",
        ~"CREATE INDEX IF NOT EXISTS shigoto_jobs_archive_queue_idx ON shigoto_jobs_archive (queue)",
        ~"CREATE INDEX IF NOT EXISTS shigoto_jobs_archive_inserted_at_idx ON shigoto_jobs_archive (inserted_at)",
        ~"CREATE INDEX IF NOT EXISTS shigoto_jobs_archive_archived_at_idx ON shigoto_jobs_archive (archived_at)"
    ].

v6_statements() ->
    [
        %% Workflow context: a job's own result and the accumulated results of its
        %% predecessors, both JSON-encodable and stored as JSONB.
        ~"ALTER TABLE shigoto_jobs ADD COLUMN IF NOT EXISTS result JSONB",
        ~"ALTER TABLE shigoto_jobs ADD COLUMN IF NOT EXISTS deps_results JSONB NOT NULL DEFAULT '{}'",
        ~"ALTER TABLE shigoto_jobs_archive ADD COLUMN IF NOT EXISTS result JSONB",
        ~"ALTER TABLE shigoto_jobs_archive ADD COLUMN IF NOT EXISTS deps_results JSONB NOT NULL DEFAULT '{}'"
    ].

v7_statements() ->
    [
        %% The claim reads jobs that are due in either waiting state. A claim
        %% for `state = 'available'` alone, from a node still on the previous
        %% version, implies this predicate and uses the same index, so the
        %% index v1 created for it goes.
        ~"""
        CREATE INDEX IF NOT EXISTS shigoto_jobs_claimable_idx
        ON shigoto_jobs (queue, scheduled_at)
        WHERE state IN ('available', 'retryable')
        """,
        ~"DROP INDEX IF EXISTS shigoto_jobs_queue_state_idx",
        %% What a waiting job does when a dependency fails; NULL means the
        %% application's default. Nullable with no default, so adding it does
        %% not rewrite the table, and nodes on the previous version ignore it.
        ~"ALTER TABLE shigoto_jobs ADD COLUMN IF NOT EXISTS on_dependency_failure TEXT",
        %% The two sweeps a node runs every rescue interval read only the
        %% jobs still waiting on a dependency and the batches still active.
        ~"""
        CREATE INDEX IF NOT EXISTS shigoto_jobs_waiting_on_idx
        ON shigoto_jobs (id)
        WHERE depends_on <> '{}' AND state IN ('available', 'retryable')
        """,
        ~"""
        CREATE INDEX IF NOT EXISTS shigoto_batches_active_idx
        ON shigoto_batches (id)
        WHERE state = 'active'
        """
    ].

v8_statements() ->
    [
        %% In the order claim_jobs/3 takes jobs, over the jobs it can take, so a
        %% claim reads the first due jobs of its queue and sorts nothing.
        %% `depends_on = '{}'` is in the predicate because a claim could
        %% otherwise only tell a waiting job apart by reading its row.
        %% Not before PostgreSQL 18: jobs not yet due are in the index as well,
        %% and only a skip scan gets a claim past them without reading each.
        iolist_to_binary([
            ~"DO $$ BEGIN IF current_setting('server_version_num')::int >= ",
            integer_to_binary(?SKIPS_FROM),
            ~"""
             THEN
              CREATE INDEX IF NOT EXISTS shigoto_jobs_claim_order_idx
              ON shigoto_jobs (queue, priority DESC, scheduled_at, id)
              WHERE state IN ('available', 'retryable') AND depends_on = '{}';
            END IF; END $$
            """
        ])
    ].
