-module(shigoto_boot_SUITE).
-behaviour(ct_suite).
-moduledoc "The application holds its queues back while the schema cannot be migrated.".

-include_lib("stdlib/include/assert.hrl").

-export([all/0, init_per_suite/1, end_per_suite/1, init_per_testcase/2, end_per_testcase/2]).
-export([
    queues_wait_for_the_migration/1,
    notifier_survives_while_queues_wait/1,
    a_queue_failing_on_the_late_path_is_logged/1,
    boot_does_not_retry_a_refused_migration/1,
    a_role_that_does_not_own_the_tables_takes_no_lock/1,
    a_role_that_may_not_create_the_tables_is_refused_once/1,
    the_migrator_stops_before_the_queue_supervisor/1,
    retries_asked_together_run_once/1,
    an_unstamped_schema_boots_with_a_dml_role/1,
    the_heartbeat_stops_after_the_queues_and_executors/1,
    a_node_that_cuts_the_shutdown_short_is_warned_about/1,
    a_node_that_requires_encryption_without_a_key_does_not_start/1,
    a_node_whose_notifier_minato_will_not_connect_with_does_not_start/1,
    a_node_whose_notifier_cannot_reach_its_server_starts/1,
    a_node_without_workers_does_not_start/1,
    every_column_is_an_atom_once_the_database_module_is_loaded/1
]).

-define(POOL, shigoto_test_pool).
-define(LIMITED_POOL, shigoto_limited_pool).
-define(DML_POOL, shigoto_dml_pool).
-define(EMPTY_POOL, shigoto_empty_pool).

all() ->
    [
        queues_wait_for_the_migration,
        notifier_survives_while_queues_wait,
        a_queue_failing_on_the_late_path_is_logged,
        boot_does_not_retry_a_refused_migration,
        a_role_that_does_not_own_the_tables_takes_no_lock,
        a_role_that_may_not_create_the_tables_is_refused_once,
        the_migrator_stops_before_the_queue_supervisor,
        retries_asked_together_run_once,
        an_unstamped_schema_boots_with_a_dml_role,
        the_heartbeat_stops_after_the_queues_and_executors,
        a_node_that_cuts_the_shutdown_short_is_warned_about,
        a_node_that_requires_encryption_without_a_key_does_not_start,
        a_node_whose_notifier_minato_will_not_connect_with_does_not_start,
        a_node_whose_notifier_cannot_reach_its_server_starts,
        a_node_without_workers_does_not_start,
        every_column_is_an_atom_once_the_database_module_is_loaded
    ].

init_per_suite(Config) ->
    {ok, _} = application:ensure_all_started(minato),
    {ok, _} = application:ensure_all_started(telemetry),
    ok = shigoto_test_repo:start(),
    ok = shigoto_migration:up(?POOL),
    case application:load(shigoto) of
        ok -> ok;
        {error, {already_loaded, shigoto}} -> ok
    end,
    application:set_env(shigoto, pool, ?POOL),
    Config.

end_per_suite(_Config) ->
    application:unset_env(shigoto, queues),
    shigoto_migration:down(?POOL),
    ok.

init_per_testcase(_TestCase, Config) ->
    _ = persistent_term:erase({shigoto_migration, unstamped_warned}),
    application:set_env(shigoto, queues, [{~"boot_probe", 1}]),
    Config.

end_per_testcase(_TestCase, _Config) ->
    _ = application:stop(shigoto),
    _ = persistent_term:erase({shigoto_migrator, pending}),
    application:unset_env(shigoto, notifier),
    application:unset_env(shigoto, fanout_queues),
    application:unset_env(shigoto, shutdown_timeout),
    application:unset_env(kernel, shutdown_timeout),
    application:unset_env(shigoto, require_encrypted),
    application:unset_env(shigoto, encryption_key),
    application:set_env(shigoto, pool, ?POOL),
    ok = shigoto_test_workers:restore(),
    ok = shigoto_migration:up(?POOL).

%% A key that was meant to come from a secret and did not.
a_node_that_requires_encryption_without_a_key_does_not_start(_Config) ->
    application:set_env(shigoto, require_encrypted, true),
    ?assertMatch(
        {error,
            {shigoto, {
                {shigoto_config, {invalid, require_encrypted, no_encryption_key}},
                {shigoto_app, start, _}
            }}},
        application:ensure_all_started(shigoto)
    ).

%% TLS options without `ssl => true` are a connection minato does not open,
%% so this notifier could never listen.
a_node_whose_notifier_minato_will_not_connect_with_does_not_start(_Config) ->
    application:set_env(
        shigoto, notifier, (connection())#{ssl_options => [{verify, verify_peer}]}
    ),
    ?assertMatch(
        {error,
            {shigoto, {
                {shigoto_config, {invalid, notifier, {invalid_option, ssl_options}}},
                {shigoto_app, start, _}
            }}},
        application:ensure_all_started(shigoto)
    ).

%% Nothing listens on the port. That is a server to wait for, not a setting
%% to refuse: the node starts, its queues run, and the notifier keeps asking.
a_node_whose_notifier_cannot_reach_its_server_starts(_Config) ->
    application:set_env(shigoto, notifier, (connection())#{port => 1}),
    _ = minato:stop_listener(shigoto_listener),
    ok = shigoto_log_probe:attach(),
    try
        {ok, _} = application:ensure_all_started(shigoto),
        ok = wait_for(fun() -> not_listening_reported() =/= [] end, 50),
        ?assertNot(notifier_listening()),
        ?assert(is_pid(whereis(shigoto_listener))),
        ?assertMatch(
            [{{shigoto_queue, ~"boot_probe"}, Pid, _, _}] when is_pid(Pid),
            supervisor:which_children(shigoto_queue_sup)
        )
    after
        shigoto_log_probe:detach(),
        minato:stop_listener(shigoto_listener)
    end.

not_listening_reported() ->
    receive
        {log, warning, #{msg := ~"shigoto_notifier_not_listening", reason := Reason}} ->
            [Reason | not_listening_reported()]
    after 0 -> []
    end.

%% Without the list a job row could name any module that exports perform/1.
a_node_without_workers_does_not_start(_Config) ->
    ok = application:unset_env(shigoto, workers),
    ?assertMatch(
        {error,
            {shigoto, {
                {shigoto_config, {invalid, workers, undefined}},
                {shigoto_app, start, _}
            }}},
        application:ensure_all_started(shigoto)
    ),
    ok = application:set_env(shigoto, workers, []),
    ok = application:unset_env(shigoto, queues),
    ?assertMatch(
        {error, {shigoto, {{shigoto_config, {invalid, workers, []}}, _}}},
        application:ensure_all_started(shigoto)
    ),
    ok = application:set_env(shigoto, queues, []),
    try
        {ok, _} = application:ensure_all_started(shigoto)
    after
        application:unset_env(shigoto, queues)
    end.

%% A client that makes no atom for a name the server sends answers a column
%% under an atom only where the atom exists already. A node that has loaded
%% nothing of shigoto but `shigoto_db` stands for the worst case: a row handed
%% to a module that is loaded after the row was read.
every_column_is_an_atom_once_the_database_module_is_loaded(_Config) ->
    Tables = [~"shigoto_batches", ~"shigoto_cron", ~"shigoto_jobs", ~"shigoto_jobs_archive"],
    %% A table the migration gains has to be named here, and its columns below.
    #{rows := Found} = shigoto_db:query(
        ?POOL,
        ~"""
        SELECT table_name::text AS name FROM information_schema.tables
        WHERE table_schema = current_schema() AND table_name LIKE 'shigoto\_%'
        ORDER BY 1
        """,
        []
    ),
    ?assertEqual(Tables, [Name || #{name := Name} <- Found]),
    #{rows := Rows} = shigoto_db:query(
        ?POOL,
        ~"""
        SELECT DISTINCT column_name::text AS name FROM information_schema.columns
        WHERE table_schema = current_schema() AND table_name::text = ANY($1::text[])
        ORDER BY 1
        """,
        [Tables]
    ),
    Columns = [Name || #{name := Name} <- Rows],
    ?assert(length(Columns) > 30),
    {ok, Peer, _Node} = peer:start_link(#{
        connection => standard_io, args => code_path_args(code:get_path())
    }),
    try
        {module, shigoto_db} = peer:call(Peer, code, ensure_loaded, [shigoto_db]),
        ?assertEqual([], [Name || Name <- Columns, not is_atom_on(Peer, Name)]),
        Named = [
            atom_to_binary(Column)
         || Column <- named_columns(peer:call(Peer, shigoto_db, columns, []))
        ],
        ?assertEqual(Columns, lists:sort(Named))
    after
        peer:stop(Peer)
    end.

-spec code_path_args([string()]) -> [string()].
code_path_args([]) ->
    [];
code_path_args([Dir | Dirs]) ->
    case filelib:is_dir(Dir) of
        true -> ["-pa", Dir | code_path_args(Dirs)];
        false -> code_path_args(Dirs)
    end.

-spec named_columns(term()) -> [atom()].
named_columns(Columns) when is_list(Columns) ->
    [Column || Column <- Columns, is_atom(Column)].

is_atom_on(Peer, Name) ->
    try peer:call(Peer, erlang, binary_to_existing_atom, [Name]) of
        Atom -> is_atom(Atom)
    catch
        error:badarg -> false
    end.

%% A supervisor stops its children last started first.
the_heartbeat_stops_after_the_queues_and_executors(_Config) ->
    {ok, _} = application:ensure_all_started(shigoto),
    StopOrder = [Id || {Id, _Pid, _Type, _Modules} <- supervisor:which_children(shigoto_sup)],
    Before = fun(First, Then) ->
        lists:member(Then, lists:dropwhile(fun(Id) -> Id =/= First end, StopOrder))
    end,
    ?assert(Before(shigoto_queue_sup, shigoto_executor_sup)),
    ?assert(Before(shigoto_executor_sup, shigoto_heartbeat)),
    ?assertEqual(shigoto_heartbeat, lists:last(StopOrder)).

a_node_that_cuts_the_shutdown_short_is_warned_about(_Config) ->
    application:set_env(shigoto, shutdown_timeout, 15000),
    ?assertEqual(16000 + shigoto_executor_sup:stop_timeout(), shigoto_config:shutdown_budget()),
    ok = shigoto_log_probe:attach(),
    try
        application:set_env(kernel, shutdown_timeout, 60000),
        {ok, _} = application:ensure_all_started(shigoto),
        receive
            {log, warning, #{msg := ~"shigoto_shutdown_cut_short"} = Unexpected} ->
                ct:fail({warned_with_time_to_stop, Unexpected})
        after 200 -> ok
        end,
        ok = application:stop(shigoto),
        application:set_env(kernel, shutdown_timeout, 10000),
        {ok, _} = application:ensure_all_started(shigoto),
        receive
            {log, warning, #{msg := ~"shigoto_shutdown_cut_short"} = Report} ->
                ?assertMatch(#{kernel_shutdown_timeout := 10000, needed := 24000}, Report)
        after 2000 -> ct:fail(no_shutdown_warning)
        end
    after
        shigoto_log_probe:detach()
    end.

queues_wait_for_the_migration(_Config) ->
    #{} = shigoto_db:query(?POOL, ~"COMMENT ON TABLE shigoto_jobs IS 'shigoto 5'", []),
    Reader = read_the_archive(),
    try
        {ok, _} = application:ensure_all_started(shigoto),
        ?assertEqual([], supervisor:which_children(shigoto_queue_sup)),
        ?assert(is_pid(whereis(shigoto_migrator)))
    after
        stop_reader(Reader)
    end,
    ok = shigoto_migrator:retry_now(),
    ok = wait_for(fun() -> supervisor:which_children(shigoto_queue_sup) =/= [] end, 50),
    ?assertMatch(
        [{{shigoto_queue, ~"boot_probe"}, _, _, _}], supervisor:which_children(shigoto_queue_sup)
    ),
    ok = wait_for(fun() -> whereis(shigoto_migrator) =:= undefined end, 50),
    ?assertEqual(not_running, shigoto_migrator:retry_now()),
    ?assertMatch(
        #{rows := [#{version := ~"shigoto 8"}]},
        shigoto_db:query(?POOL, ~"SELECT obj_description('shigoto_jobs'::regclass) AS version", [])
    ).

notifier_survives_while_queues_wait(_Config) ->
    application:set_env(shigoto, notifier, connection()),
    ok = refused_migration(),
    {ok, _} = application:ensure_all_started(shigoto),
    ok = wait_for(fun notifier_listening/0, 50),
    Pids = {whereis(shigoto_sup), whereis(shigoto_notifier)},
    [
        #{} = shigoto_db:query(?POOL, ~"SELECT pg_notify('shigoto_jobs_insert', $1)", [Q])
     || Q <- [~"boot_probe", ~"", ~"other"],
        _ <- lists:seq(1, 5)
    ],
    timer:sleep(1000),
    ?assertEqual(Pids, {whereis(shigoto_sup), whereis(shigoto_notifier)}),
    ?assertEqual({error, migration_pending}, shigoto:add_queue(~"late", 1)),
    ?assertMatch(
        {error, #{status := unhealthy, reason := migration_pending}}, shigoto:health()
    ),
    ?assertEqual({error, not_found}, shigoto:pause_queue(~"boot_probe")),
    ok = shigoto_migration:up(?POOL),
    ok = shigoto_migrator:retry_now(),
    ok = wait_for(fun() -> whereis(shigoto_migrator) =:= undefined end, 50),
    ?assertMatch(
        [{{shigoto_queue, ~"boot_probe"}, _, _, _}], supervisor:which_children(shigoto_queue_sup)
    ),
    ?assertEqual(Pids, {whereis(shigoto_sup), whereis(shigoto_notifier)}),
    ?assertMatch({ok, _}, shigoto:add_queue(~"late", 1)),
    ?assertMatch({ok, #{status := ok}}, shigoto:health()).

a_queue_failing_on_the_late_path_is_logged(_Config) ->
    {ok, _} = application:ensure_all_started(shigoto),
    application:set_env(shigoto, queues, [{~"boot_probe", 1}, {~"late_probe", 1}]),
    application:set_env(shigoto, fanout_queues, [{~"bad_fanout", 1, not_a_map}]),
    Self = self(),
    ok = telemetry:attach(
        start_failed,
        [shigoto, queue, start_failed],
        fun(_Event, _Measurements, Metadata, _HandlerConfig) -> Self ! {start_failed, Metadata} end,
        undefined
    ),
    ok = shigoto_log_probe:attach(),
    try
        {ok, Migrator} = shigoto_migrator:start_link(),
        unlink(Migrator),
        Ref = monitor(process, Migrator),
        ok = shigoto_migrator:retry_now(),
        receive
            {'DOWN', Ref, process, Migrator, Exit} -> ?assertEqual(normal, Exit)
        after 5000 -> ct:fail(migrator_did_not_stop)
        end,
        receive
            {log, error, #{msg := ~"shigoto_queue_start_failed"} = Report} ->
                ?assertMatch(#{queue := ~"bad_fanout", reason := _}, Report)
        after 2000 -> ct:fail(no_queue_start_failed_log)
        end,
        receive
            {start_failed, Metadata} -> ?assertMatch(#{queue := ~"bad_fanout"}, Metadata)
        after 2000 -> ct:fail(no_start_failed_telemetry)
        end
    after
        shigoto_log_probe:detach(),
        telemetry:detach(start_failed)
    end,
    ?assertEqual(
        [{shigoto_queue, ~"boot_probe"}, {shigoto_queue, ~"late_probe"}],
        lists:sort([
            Id
         || {Id, Pid, _, _} <- supervisor:which_children(shigoto_queue_sup), is_pid(Pid)
        ])
    ).

boot_does_not_retry_a_refused_migration(_Config) ->
    _ = shigoto_db:query(?POOL, ~"DROP ROLE IF EXISTS shigoto_limited", []),
    #{} = shigoto_db:query(?POOL, ~"CREATE ROLE shigoto_limited LOGIN PASSWORD 'limited'", []),
    {ok, _} = shigoto_db:start_pool(
        ?LIMITED_POOL, (connection())#{
            user => "shigoto_limited", password => "limited", pool_size => 1
        }
    ),
    #{} = shigoto_db:query(?POOL, ~"COMMENT ON TABLE shigoto_jobs IS 'shigoto 5'", []),
    ?assertEqual({error, not_owner}, shigoto_migration:up(?LIMITED_POOL)),
    Started = erlang:monotonic_time(millisecond),
    ?assertNot(shigoto_migrator:boot(?LIMITED_POOL)),
    ?assert(erlang:monotonic_time(millisecond) - Started < 1000).

%% A role with UPDATE on the jobs table gets its ACCESS EXCLUSIVE lock, and
%% every claim and insert would wait behind its wait for it, on each retry,
%% before the first statement refused it. With another transaction writing,
%% that wait is the whole lock_timeout.
a_role_that_does_not_own_the_tables_takes_no_lock(_Config) ->
    ok = refused_migration(),
    Self = self(),
    Writer = spawn_link(fun() ->
        shigoto_db:transaction(?POOL, fun() ->
            {ok, _} = shigoto_repo:insert_job(
                ?POOL, #{worker => shigoto_test_worker, args => #{}}, #{}
            ),
            Self ! writing,
            receive
                stop -> ok
            end
        end)
    end),
    receive
        writing -> ok
    after 5000 -> ct:fail(writer_did_not_start)
    end,
    try
        {Micros, Result} = timer:tc(fun() -> shigoto_migration:up(?DML_POOL) end),
        ?assertEqual({error, not_owner}, Result),
        ?assert(Micros < 250000)
    after
        Writer ! stop
    end.

%% In a schema with no tables there is nothing to own: the first CREATE is
%% what refuses the role, with an error a retry cannot fix.
a_role_that_may_not_create_the_tables_is_refused_once(_Config) ->
    _ = [
        #{} = shigoto_db:query(?POOL, SQL, [])
     || SQL <- [
            ~"CREATE SCHEMA IF NOT EXISTS shigoto_empty",
            ~"""
            DO $$ BEGIN
              IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'shigoto_empty') THEN
                CREATE ROLE shigoto_empty LOGIN PASSWORD 'empty';
              END IF;
            END $$
            """,
            ~"GRANT USAGE ON SCHEMA shigoto_empty TO shigoto_empty",
            ~"ALTER ROLE shigoto_empty SET search_path = shigoto_empty"
        ]
    ],
    case
        shigoto_db:start_pool(
            ?EMPTY_POOL,
            (connection())#{user => "shigoto_empty", password => "empty", pool_size => 1}
        )
    of
        {ok, _} -> ok;
        {error, {already_started, _}} -> ok
    end,
    ?assertMatch(
        {error, {pgsql_error, #{code := ~"42501"}}}, shigoto_migration:up(?EMPTY_POOL)
    ),
    Started = erlang:monotonic_time(millisecond),
    ?assertNot(shigoto_migrator:boot(?EMPTY_POOL)),
    ?assert(erlang:monotonic_time(millisecond) - Started < 1000).

retries_asked_together_run_once(_Config) ->
    ok = limited_pool(),
    application:set_env(shigoto, pool, ?LIMITED_POOL),
    #{} = shigoto_db:query(?POOL, ~"COMMENT ON TABLE shigoto_jobs IS 'shigoto 5'", []),
    Self = self(),
    ok = telemetry:attach(
        pending,
        [shigoto, migration, pending],
        fun(_Event, _Measurements, _Metadata, _HandlerConfig) -> Self ! migration_pending end,
        undefined
    ),
    {ok, Migrator} = shigoto_migrator:start_link(),
    try
        ok = sys:suspend(Migrator),
        [ok = shigoto_migrator:retry_now() || _ <- lists:seq(1, 50)],
        ok = sys:resume(Migrator),
        _ = sys:get_state(Migrator),
        ?assertEqual(1, count_pending(0)),
        ?assertEqual({error, unknown_call}, gen_server:call(Migrator, anything))
    after
        unlink(Migrator),
        exit(Migrator, kill),
        telemetry:detach(pending),
        application:set_env(shigoto, pool, ?POOL)
    end.

%% Children stop in reverse start order, and which_children lists them in that
%% order: a retry that succeeds during shutdown must not find the queue
%% supervisor already stopping.
the_migrator_stops_before_the_queue_supervisor(_Config) ->
    ok = refused_migration(),
    {ok, _} = application:ensure_all_started(shigoto),
    ?assertEqual([], supervisor:which_children(shigoto_queue_sup)),
    Ids = [Id || {Id, _, _, _} <- supervisor:which_children(shigoto_sup)],
    ?assert(position(shigoto_migrator, Ids) < position(shigoto_queue_sup, Ids)).

position(Id, Ids) ->
    length(lists:takewhile(fun(Other) -> Other =/= Id end, Ids)).

an_unstamped_schema_boots_with_a_dml_role(_Config) ->
    #{} = shigoto_db:query(?POOL, ~"COMMENT ON TABLE shigoto_jobs IS NULL", []),
    ok = dml_pool(),
    application:set_env(shigoto, pool, ?DML_POOL),
    ok = shigoto_log_probe:attach(),
    try
        ?assertEqual(ok, shigoto_migration:up(?DML_POOL)),
        receive
            {log, warning, #{msg := ~"shigoto_schema_unstamped"} = Report} ->
                ?assertMatch(#{action := _}, Report)
        after 2000 -> ct:fail(no_unstamped_warning)
        end,
        {ok, _} = application:ensure_all_started(shigoto),
        ?assertEqual(undefined, whereis(shigoto_migrator)),
        ?assertMatch(
            [{{shigoto_queue, ~"boot_probe"}, _, _, _}],
            supervisor:which_children(shigoto_queue_sup)
        )
    after
        shigoto_log_probe:detach()
    end.

count_pending(Count) ->
    receive
        migration_pending -> count_pending(Count + 1)
    after 500 -> Count
    end.

%% A node whose schema is behind, and whose role may not change it. The boot
%% is refused once and does not try again, where a lock it has to wait for
%% costs it five attempts some seconds apart: queues_wait_for_the_migration
%% is the case that waits those out.
refused_migration() ->
    ok = dml_pool(),
    application:set_env(shigoto, pool, ?DML_POOL),
    #{} = shigoto_db:query(?POOL, ~"COMMENT ON TABLE shigoto_jobs IS 'shigoto 5'", []),
    ok.

%% The grants are given again every time: they go with the tables, which a
%% suite before this one may have dropped and made anew.
dml_pool() ->
    [
        #{} = shigoto_db:query(?POOL, SQL, [])
     || SQL <- [
            ~"""
            DO $$ BEGIN
              IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'shigoto_dml') THEN
                CREATE ROLE shigoto_dml LOGIN PASSWORD 'dml';
              END IF;
            END $$
            """,
            ~"GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO shigoto_dml",
            ~"GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO shigoto_dml"
        ]
    ],
    case
        shigoto_db:start_pool(
            ?DML_POOL, (connection())#{user => "shigoto_dml", password => "dml", pool_size => 2}
        )
    of
        {ok, _} -> ok;
        {error, {already_started, _}} -> ok
    end.

limited_pool() ->
    #{} = shigoto_db:query(
        ?POOL,
        ~"""
        DO $$ BEGIN
          IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'shigoto_limited') THEN
            CREATE ROLE shigoto_limited LOGIN PASSWORD 'limited';
          END IF;
        END $$
        """,
        []
    ),
    case
        shigoto_db:start_pool(
            ?LIMITED_POOL,
            (connection())#{user => "shigoto_limited", password => "limited", pool_size => 1}
        )
    of
        {ok, _} -> ok;
        {error, {already_started, _}} -> ok
    end.

connection() ->
    #{
        host => "localhost",
        port => shigoto_test_repo:port(),
        database => "shigoto_test",
        user => "postgres",
        password => "root"
    }.

notifier_listening() ->
    case sys:get_state(shigoto_notifier) of
        State when is_tuple(State) -> element(2, State) =/= undefined
    end.

read_the_archive() ->
    Self = self(),
    Reader = spawn(fun() ->
        shigoto_db:transaction(?POOL, fun() ->
            #{} = shigoto_db:query(?POOL, ~"SELECT count(*) FROM shigoto_jobs_archive", []),
            Self ! reading,
            receive
                stop -> ok
            end
        end)
    end),
    receive
        reading -> Reader
    after 5000 -> ct:fail(reader_did_not_start)
    end.

stop_reader(Reader) ->
    Ref = monitor(process, Reader),
    Reader ! stop,
    receive
        {'DOWN', Ref, process, Reader, _} -> ok
    after 5000 -> ct:fail(reader_did_not_stop)
    end.

wait_for(_Check, 0) ->
    ct:fail(condition_not_met);
wait_for(Check, Tries) ->
    case Check() of
        true ->
            ok;
        false ->
            timer:sleep(100),
            wait_for(Check, Tries - 1)
    end.
