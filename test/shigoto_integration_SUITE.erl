-module(shigoto_integration_SUITE).
-behaviour(ct_suite).
-include_lib("stdlib/include/assert.hrl").
-include_lib("proctor/include/wait.hrl").

-export([
    all/0,
    init_per_suite/1,
    end_per_suite/1,
    groups/0,
    init_per_group/2,
    end_per_group/2,
    init_per_testcase/2,
    end_per_testcase/2
]).
-export([forward/4]).
-export([
    test_insert_and_claim/1,
    test_job_execution_success/1,
    test_job_execution_failure/1,
    test_a_lost_claim_is_reported_not_recorded/1,
    test_a_crash_is_recorded_as_class_and_reason/1,
    test_cancel_job/1,
    test_retry_job/1,
    test_drain_queue/1,
    test_migration/1,
    test_migration_reports_failure/1,
    test_concurrent_migrations/1,
    test_migration_refuses_an_open_transaction/1,
    test_schema_version_covers_every_version/1,
    test_current_migration_does_not_block_claims/1,
    test_migration_behind_a_reader_times_out/1,
    test_newer_schema_is_left_alone/1,
    test_claim_order_index_is_built_from_postgresql_18/1,
    test_a_move_to_postgresql_18_builds_the_claim_order_index/1,
    test_version_7_is_current_before_postgresql_18/1,
    test_migration_keeps_a_claim_order_index_an_operator_built/1,
    test_migration_reports_a_claim_order_index_whose_build_failed/1,
    test_migration_reports_a_relation_that_took_the_claim_index_name/1,
    test_schema_without_a_version_is_current_with_what_its_server_gets/1,
    test_huge_schema_comment_is_not_a_version/1,
    test_migration_does_not_queue_behind_a_reader/1,
    test_migration_succeeds_under_steady_writes/1,
    test_comment_with_a_trailing_newline_is_not_a_version/1,
    test_migration_keeps_the_indexes_an_operator_built/1,
    test_migration_refuses_an_index_whose_build_failed/1,
    test_commit_refused_raises/1,
    test_commit_unanswered_raises/1,
    test_an_answer_still_arriving_at_its_deadline_is_cancelled/1,
    test_a_cancelled_answer_rolls_its_transaction_back/1,
    test_a_statement_in_a_transaction_is_waited_for_until_it_ends/1,
    test_a_pool_and_a_listener_are_opened_with_the_options_given/1,
    test_a_column_no_module_names_is_answered_under_a_binary/1,
    test_worker_inherits_logger_metadata/1,
    test_prune_old_jobs/1,
    test_unique_prevents_duplicate/1,
    test_unique_different_args_allowed/1,
    test_unique_period_expiry/1,
    test_unique_states_filter/1,
    test_unique_replace_fields/1,
    test_replace_leaves_a_job_that_finished_meanwhile/1,
    test_a_job_ending_during_the_archive_pass_is_not_lost/1,
    test_unique_worker_callback/1,
    test_unique_opts_override/1,
    test_unique_different_queues_allowed/1,
    test_unique_key_stored/1,
    test_replace_args_stay_encrypted/1,
    test_error_stacktrace_redacts_args/1,
    test_unique_concurrent_insert/1,
    test_non_unique_has_null_key/1,
    test_worker_defaults_applied/1,
    test_worker_defaults_overridden/1,
    test_worker_defaults_partial/1,
    test_job_timeout/1,
    test_cancel_executing_job/1,
    test_snooze_job/1,
    test_transaction_commit/1,
    test_transaction_rollback/1,
    test_transaction_telemetry_deferred/1,
    test_transaction_commit_rollback_no_telemetry/1,
    test_transaction_nested/1,
    test_transaction_pool_option/1,
    test_insert_conflict_no_crash/1,
    test_prune_archive/1,
    test_cancel_no_pool/1,
    test_cancel_by_no_pool/1,
    test_retry_no_pool/1,
    test_retry_by_no_pool/1,
    test_cancel_by_in_transaction/1,
    test_global_concurrency_single_admitted/1,
    test_global_concurrency_admits_one_of_two/1,
    test_global_concurrency_admits_two_of_three/1,
    test_stager_surfaces_due_queue/1,
    test_stager_ignores_not_yet_due/1,
    test_stager_surfaces_a_due_retry/1,
    test_stager_stage_once_fails_soft/1,
    test_result_stored_on_ok_tuple/1,
    test_plain_ok_stores_null/1,
    test_deps_results_passed_to_dependent/1,
    test_deps_results_null_for_plain_ok_predecessor/1,
    test_deps_results_integer_key/1,
    test_deps_results_fan_in/1
]).

-define(POOL, shigoto_test_pool).

all() ->
    [
        test_migration,
        test_migration_reports_failure,
        test_concurrent_migrations,
        test_migration_refuses_an_open_transaction,
        test_schema_version_covers_every_version,
        test_current_migration_does_not_block_claims,
        test_migration_behind_a_reader_times_out,
        test_newer_schema_is_left_alone,
        test_claim_order_index_is_built_from_postgresql_18,
        test_a_move_to_postgresql_18_builds_the_claim_order_index,
        test_version_7_is_current_before_postgresql_18,
        test_migration_keeps_a_claim_order_index_an_operator_built,
        test_migration_reports_a_claim_order_index_whose_build_failed,
        test_migration_reports_a_relation_that_took_the_claim_index_name,
        test_schema_without_a_version_is_current_with_what_its_server_gets,
        test_huge_schema_comment_is_not_a_version,
        test_migration_does_not_queue_behind_a_reader,
        test_migration_succeeds_under_steady_writes,
        test_comment_with_a_trailing_newline_is_not_a_version,
        test_migration_keeps_the_indexes_an_operator_built,
        test_migration_refuses_an_index_whose_build_failed,
        test_commit_refused_raises,
        test_commit_unanswered_raises,
        test_an_answer_still_arriving_at_its_deadline_is_cancelled,
        test_a_cancelled_answer_rolls_its_transaction_back,
        test_a_statement_in_a_transaction_is_waited_for_until_it_ends,
        test_a_pool_and_a_listener_are_opened_with_the_options_given,
        test_a_column_no_module_names_is_answered_under_a_binary,
        test_worker_inherits_logger_metadata,
        test_insert_and_claim,
        test_job_execution_success,
        test_job_execution_failure,
        test_a_lost_claim_is_reported_not_recorded,
        test_a_crash_is_recorded_as_class_and_reason,
        test_cancel_job,
        test_retry_job,
        test_drain_queue,
        test_prune_old_jobs,
        test_unique_prevents_duplicate,
        test_unique_different_args_allowed,
        test_unique_period_expiry,
        test_unique_states_filter,
        test_unique_replace_fields,
        test_replace_leaves_a_job_that_finished_meanwhile,
        test_a_job_ending_during_the_archive_pass_is_not_lost,
        test_unique_worker_callback,
        test_unique_opts_override,
        test_unique_different_queues_allowed,
        test_unique_key_stored,
        test_unique_concurrent_insert,
        test_non_unique_has_null_key,
        test_worker_defaults_applied,
        test_worker_defaults_overridden,
        test_worker_defaults_partial,
        test_job_timeout,
        test_cancel_executing_job,
        test_snooze_job,
        test_transaction_commit,
        test_transaction_rollback,
        test_transaction_telemetry_deferred,
        test_transaction_commit_rollback_no_telemetry,
        test_transaction_nested,
        test_transaction_pool_option,
        test_insert_conflict_no_crash,
        test_prune_archive,
        test_cancel_no_pool,
        test_cancel_by_no_pool,
        test_retry_no_pool,
        test_retry_by_no_pool,
        test_cancel_by_in_transaction,
        test_global_concurrency_single_admitted,
        test_global_concurrency_admits_one_of_two,
        test_global_concurrency_admits_two_of_three,
        test_stager_surfaces_due_queue,
        test_stager_ignores_not_yet_due,
        test_stager_surfaces_a_due_retry,
        test_stager_stage_once_fails_soft,
        test_result_stored_on_ok_tuple,
        test_plain_ok_stores_null,
        test_deps_results_passed_to_dependent,
        test_deps_results_null_for_plain_ok_predecessor,
        test_deps_results_integer_key,
        test_deps_results_fan_in,
        {group, frames_v1},
        {group, frames_v2}
    ].

%% The cases that store something encrypted run once with each
%% `encryption_write_format`: `v1`, the default, and `v2`.
groups() ->
    [{frames_v1, [], encrypting()}, {frames_v2, [], encrypting()}].

encrypting() ->
    [
        test_replace_args_stay_encrypted,
        test_error_stacktrace_redacts_args
    ].

init_per_group(frames_v1, Config) ->
    application:set_env(shigoto, encryption_write_format, v1),
    Config;
init_per_group(frames_v2, Config) ->
    application:set_env(shigoto, encryption_write_format, v2),
    Config.

end_per_group(_Group, _Config) ->
    application:unset_env(shigoto, encryption_write_format).

init_per_suite(Config) ->
    {ok, _} = application:ensure_all_started(minato),
    {ok, _} = application:ensure_all_started(telemetry),
    ok = shigoto_test_repo:start(),
    ok = shigoto_migration:up(shigoto_test_pool),
    Config.

end_per_suite(_Config) ->
    shigoto_migration:down(?POOL),
    ok.

init_per_testcase(TestCase, Config) ->
    _ = persistent_term:erase({shigoto_migration, unstamped_warned}),
    case waits_on_a_clock(TestCase) andalso os:getenv("SHIGOTO_SHORT") =:= "1" of
        true -> {skip, "not part of a SHIGOTO_SHORT=1 run"};
        false -> Config
    end.

%% The cases whose time is a wait in shigoto, the same on every server. A run
%% that is repeated per PostgreSQL version leaves them out.
waits_on_a_clock(test_a_statement_in_a_transaction_is_waited_for_until_it_ends) -> true;
waits_on_a_clock(_TestCase) -> false.

end_per_testcase(_TestCase, _Config) ->
    cleanup_jobs(),
    ok.

%%----------------------------------------------------------------------
%% Core tests
%%----------------------------------------------------------------------

test_migration(_Config) ->
    %% Fresh start to ensure the schema matches
    shigoto_migration:down(?POOL),
    ok = shigoto_migration:up(?POOL),
    %% Idempotent
    ok = shigoto_migration:up(?POOL).

test_migration_reports_failure(_Config) ->
    shigoto_migration:down(?POOL),
    #{} = shigoto_db:query(?POOL, ~"CREATE VIEW shigoto_jobs AS SELECT 1 AS id", []),
    try
        ?assertMatch({error, {pgsql_error, _}}, shigoto_migration:up(?POOL))
    after
        #{} = shigoto_db:query(?POOL, ~"DROP VIEW shigoto_jobs", [])
    end,
    ok = shigoto_migration:up(?POOL).

test_concurrent_migrations(_Config) ->
    shigoto_migration:down(?POOL),
    Self = self(),
    Pids = [
        spawn_link(fun() -> Self ! {self(), shigoto_migration:up(?POOL)} end)
     || _ <- [1, 2, 3]
    ],
    Results = [
        receive
            {Pid, Result} -> Result
        after 30000 -> timeout
        end
     || Pid <- Pids
    ],
    ?assertEqual([ok, ok, ok], Results).

test_migration_refuses_an_open_transaction(_Config) ->
    ?assertEqual(
        {error, in_transaction},
        shigoto_db:transaction(?POOL, fun() -> shigoto_migration:up(?POOL) end)
    ).

test_schema_version_covers_every_version(_Config) ->
    Versions = [
        binary_to_integer(Version)
     || {Function, 0} <- shigoto_migration:module_info(functions),
        [<<"v", Version/binary>>, ~"statements"] <- [
            string:split(atom_to_binary(Function), ~"_")
        ]
    ],
    ?assertEqual(lists:max(Versions), shigoto_migration:schema_version()),
    ok = shigoto_migration:up(?POOL),
    Expected = iolist_to_binary([~"shigoto ", integer_to_binary(shigoto_migration:schema_version())]),
    ?assertMatch(
        #{rows := [#{version := Expected}]},
        shigoto_db:query(?POOL, ~"SELECT obj_description('shigoto_jobs'::regclass) AS version", [])
    ).

test_current_migration_does_not_block_claims(_Config) ->
    ok = shigoto_migration:up(?POOL),
    {Migration, ClaimMs} = migrate_behind_an_archive_reader(),
    ct:pal("claim latency with a current schema and an archive reader: ~p ms", [ClaimMs]),
    ?assertEqual(ok, Migration),
    ?assert(ClaimMs < 1000).

test_migration_behind_a_reader_times_out(_Config) ->
    #{} = shigoto_db:query(?POOL, ~"COMMENT ON TABLE shigoto_jobs IS 'shigoto 5'", []),
    try
        {Migration, ClaimMs} = migrate_behind_an_archive_reader(),
        ct:pal("claim latency with a migration behind an archive reader: ~p ms", [ClaimMs]),
        ?assertEqual({error, lock_timeout}, Migration),
        ?assert(ClaimMs < 3000)
    after
        ok = shigoto_migration:up(?POOL)
    end,
    ?assertMatch(
        #{rows := [#{version := ~"shigoto 8"}]},
        shigoto_db:query(?POOL, ~"SELECT obj_description('shigoto_jobs'::regclass) AS version", [])
    ).

test_migration_keeps_the_indexes_an_operator_built(_Config) ->
    ok = as_version_6(),
    _ = [
        #{} = shigoto_db:query(?POOL, Build, [])
     || Build <- [
            <<
                "CREATE INDEX CONCURRENTLY IF NOT EXISTS shigoto_jobs_claimable_idx "
                "ON shigoto_jobs (queue, scheduled_at) WHERE state IN ('available', 'retryable')"
            >>,
            <<
                "CREATE INDEX CONCURRENTLY IF NOT EXISTS shigoto_jobs_waiting_on_idx "
                "ON shigoto_jobs (id) WHERE depends_on <> '{}' AND state IN ('available', 'retryable')"
            >>,
            <<
                "CREATE INDEX CONCURRENTLY IF NOT EXISTS shigoto_batches_active_idx "
                "ON shigoto_batches (id) WHERE state = 'active'"
            >>
        ]
    ],
    Built = version_7_indexes(),
    ?assertMatch([{_, true}, {_, true}, {_, true}], [Index || {_Name, Index} <- Built]),
    ok = shigoto_migration:up(?POOL),
    %% The same indexes, not ones built again under the table lock.
    ?assertEqual(Built, version_7_indexes()),
    ?assertNot(index_exists(~"shigoto_jobs_queue_state_idx")),
    ?assertEqual(~"shigoto 8", schema_comment()).

test_migration_refuses_an_index_whose_build_failed(_Config) ->
    ok = as_version_6(),
    _ = [
        {ok, _} = shigoto_repo:insert_job(?POOL, #{worker => shigoto_test_worker, args => #{}}, #{})
     || _ <- [1, 2]
    ],
    %% A concurrent build that fails leaves its index behind, marked invalid.
    %% Two jobs in one queue fail a unique one.
    ?assertMatch(
        {error, _},
        shigoto_db:query(
            ?POOL,
            <<
                "CREATE UNIQUE INDEX CONCURRENTLY shigoto_jobs_claimable_idx "
                "ON shigoto_jobs (queue) WHERE state IN ('available', 'retryable')"
            >>,
            []
        )
    ),
    ?assertMatch([{~"shigoto_jobs_claimable_idx", {_, false}}], version_7_indexes()),
    try
        ?assertEqual(
            {error, {invalid_index, [~"shigoto_jobs_claimable_idx"]}},
            shigoto_migration:up(?POOL)
        ),
        %% Nothing ran: the index claims use is still there.
        ?assert(index_exists(~"shigoto_jobs_queue_state_idx")),
        ?assertEqual(~"shigoto 6", schema_comment()),
        %% A boot does not sleep between attempts on it.
        {BootMicros, Current} = timer:tc(fun() -> shigoto_migrator:boot(?POOL) end),
        ?assertNot(Current),
        ?assert(BootMicros < 1000000)
    after
        #{} = shigoto_db:query(?POOL, ~"DROP INDEX IF EXISTS shigoto_jobs_claimable_idx", []),
        true = shigoto_migrator:boot(?POOL)
    end,
    ?assertMatch(
        [{_, {_, true}}, {_, {_, true}}, {_, {_, true}}], version_7_indexes()
    ),
    ?assertNot(index_exists(~"shigoto_jobs_queue_state_idx")),
    ?assertEqual(~"shigoto 8", schema_comment()).

%% The schema a 1.10 node left: version 7's indexes and column gone, the claim
%% index version 7 drops back in place.
as_version_6() ->
    _ = [
        #{} = shigoto_db:query(?POOL, SQL, [])
     || SQL <- [
            ~"DROP INDEX IF EXISTS shigoto_jobs_claimable_idx",
            ~"DROP INDEX IF EXISTS shigoto_jobs_waiting_on_idx",
            ~"DROP INDEX IF EXISTS shigoto_batches_active_idx",
            ~"DROP INDEX IF EXISTS shigoto_jobs_claim_order_idx",
            <<
                "CREATE INDEX IF NOT EXISTS shigoto_jobs_queue_state_idx "
                "ON shigoto_jobs (queue, state, scheduled_at) WHERE state = 'available'"
            >>,
            ~"ALTER TABLE shigoto_jobs DROP COLUMN IF EXISTS on_dependency_failure",
            ~"COMMENT ON TABLE shigoto_jobs IS 'shigoto 6'"
        ]
    ],
    ok.

version_7_indexes() ->
    #{rows := Rows} = shigoto_db:query(
        ?POOL,
        ~"""
        SELECT c.relname::text AS name, c.oid::bigint AS oid, i.indisvalid AS valid
        FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid
        WHERE c.relname IN (
            'shigoto_jobs_claimable_idx', 'shigoto_jobs_waiting_on_idx', 'shigoto_batches_active_idx'
        )
        ORDER BY c.relname
        """,
        []
    ),
    [{Name, {Oid, Valid}} || #{name := Name, oid := Oid, valid := Valid} <- Rows].

%% The schema a 2.0 node left: all of version 7, without version 8's index.
as_version_7() ->
    _ = [
        #{} = shigoto_db:query(?POOL, SQL, [])
     || SQL <- [
            ~"DROP INDEX IF EXISTS shigoto_jobs_claim_order_idx",
            ~"COMMENT ON TABLE shigoto_jobs IS 'shigoto 7'"
        ]
    ],
    ok.

%% `{Oid, Valid}` of version 8's index, or `missing`.
claim_order_index() ->
    #{rows := Rows} = shigoto_db:query(
        ?POOL,
        ~"""
        SELECT c.oid::bigint AS oid, i.indisvalid AS valid
        FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid
        WHERE c.relname = 'shigoto_jobs_claim_order_idx'
        """,
        []
    ),
    case Rows of
        [#{oid := Oid, valid := Valid}] -> {Oid, Valid};
        [] -> missing
    end.

%% PostgreSQL 18 skips the jobs in the index that are not due yet. An older
%% server reads past every one of them, so it is not given the index.
skips_ahead() ->
    #{rows := [#{skips := Skips}]} = shigoto_db:query(
        ?POOL, ~"SELECT current_setting('server_version_num')::int >= 180000 AS skips", []
    ),
    Skips.

%% What the cases below leave behind: the schema a migration from nothing
%% makes on this server.
as_migrated() ->
    #{} = shigoto_db:query(?POOL, ~"DROP INDEX IF EXISTS shigoto_jobs_claim_order_idx", []),
    #{} = shigoto_db:query(?POOL, ~"COMMENT ON TABLE shigoto_jobs IS 'shigoto 6'", []),
    ok = shigoto_migration:up(?POOL).

test_claim_order_index_is_built_from_postgresql_18(_Config) ->
    ok = as_version_6(),
    ok = shigoto_log_probe:attach(),
    try
        ok = shigoto_migration:up(?POOL),
        ?assertEqual(~"shigoto 8", schema_comment()),
        case skips_ahead() of
            true -> ?assertMatch({_, true}, claim_order_index());
            false -> ?assertEqual(missing, claim_order_index())
        end,
        ok = nothing_reported(),
        %% Beside the index version 7 built, not in its place.
        ?assert(index_exists(~"shigoto_jobs_claimable_idx"))
    after
        shigoto_log_probe:detach()
    end.

%% A schema that recorded version 8 on an older server has no index. On
%% PostgreSQL 18 it is not current until it has one, so the move to 18 does
%% not leave it without the index for good.
test_a_move_to_postgresql_18_builds_the_claim_order_index(_Config) ->
    #{} = shigoto_db:query(?POOL, ~"DROP INDEX IF EXISTS shigoto_jobs_claim_order_idx", []),
    ?assertEqual(~"shigoto 8", schema_comment()),
    try
        ok = shigoto_migration:up(?POOL),
        ?assertEqual(~"shigoto 8", schema_comment()),
        case skips_ahead() of
            true -> ?assertMatch({_, true}, claim_order_index());
            false -> ?assertEqual(missing, claim_order_index())
        end
    after
        ok = as_migrated()
    end.

%% Version 8 is nothing before PostgreSQL 18, so a schema at version 7 is left
%% alone there, as a current one is: a node whose role may not migrate starts.
test_version_7_is_current_before_postgresql_18(_Config) ->
    ok = as_version_7(),
    try
        ok = shigoto_migration:up(?POOL),
        case skips_ahead() of
            true ->
                ?assertMatch({_, true}, claim_order_index()),
                ?assertEqual(~"shigoto 8", schema_comment());
            false ->
                ?assertEqual(missing, claim_order_index()),
                ?assertEqual(~"shigoto 7", schema_comment())
        end
    after
        ok = as_migrated()
    end.

test_migration_keeps_a_claim_order_index_an_operator_built(_Config) ->
    ok = as_version_6(),
    ok = shigoto_log_probe:attach(),
    try
        #{} = shigoto_db:query(
            ?POOL,
            ~"""
            CREATE INDEX CONCURRENTLY IF NOT EXISTS shigoto_jobs_claim_order_idx
            ON shigoto_jobs (queue, priority DESC, scheduled_at, id)
            WHERE state IN ('available', 'retryable') AND depends_on = '{}'
            """,
            []
        ),
        {_, true} = Built = claim_order_index(),
        ok = shigoto_migration:up(?POOL),
        %% On every server: one built by hand before PostgreSQL 18 stays too.
        ?assertEqual(Built, claim_order_index()),
        ?assertEqual(~"shigoto 8", schema_comment()),
        ok = nothing_reported()
    after
        shigoto_log_probe:detach(),
        ok = as_migrated()
    end.

%% Version 8 drops nothing, so an index claims cannot use is reported, not
%% refused: the version is recorded and the queues start.
test_migration_reports_a_claim_order_index_whose_build_failed(_Config) ->
    ok = shigoto_log_probe:attach(),
    try
        ok = as_version_6(),
        _ = [
            {ok, _} = shigoto_repo:insert_job(
                ?POOL, #{worker => shigoto_test_worker, args => #{}}, #{}
            )
         || _ <- [1, 2]
        ],
        ?assertMatch(
            {error, _},
            shigoto_db:query(
                ?POOL,
                ~"""
                CREATE UNIQUE INDEX CONCURRENTLY shigoto_jobs_claim_order_idx
                ON shigoto_jobs (queue) WHERE state IN ('available', 'retryable')
                """,
                []
            )
        ),
        ?assertMatch({_, false}, claim_order_index()),
        ?assertEqual(ok, shigoto_migration:up(?POOL)),
        ?assertMatch(#{kind := ~"i"}, unusable_claim_index()),
        ?assertEqual(~"shigoto 8", schema_comment())
    after
        shigoto_log_probe:detach(),
        ok = as_migrated()
    end.

%% A role that may create tables in the schema can take the index's name.
%% `CREATE INDEX IF NOT EXISTS` is satisfied by it, so it is reported.
test_migration_reports_a_relation_that_took_the_claim_index_name(_Config) ->
    ok = as_version_6(),
    #{} = shigoto_db:query(?POOL, ~"CREATE TABLE shigoto_jobs_claim_order_idx (x int)", []),
    ok = shigoto_log_probe:attach(),
    try
        ?assertEqual(ok, shigoto_migration:up(?POOL)),
        ?assertMatch(#{kind := ~"r", owner := _}, unusable_claim_index()),
        ?assertEqual(~"shigoto 8", schema_comment())
    after
        shigoto_log_probe:detach(),
        #{} = shigoto_db:query(?POOL, ~"DROP TABLE shigoto_jobs_claim_order_idx", []),
        ok = as_migrated()
    end.

nothing_reported() ->
    receive
        {log, warning, #{msg := ~"shigoto_claim_index_unusable"} = Report} ->
            ct:fail({reported_a_usable_index, Report})
    after 200 -> ok
    end.

unusable_claim_index() ->
    receive
        {log, warning, #{msg := ~"shigoto_claim_index_unusable"} = Report} -> Report
    after 2000 -> ct:fail(no_unusable_claim_index_warning)
    end.

%% Without its comment a schema is current with all of the newest versions in
%% place. Before PostgreSQL 18 that is version 7's column. From 18 on it is
%% the index as well: a schema that lacks it is migrated, which also records
%% the version.
test_schema_without_a_version_is_current_with_what_its_server_gets(_Config) ->
    ok = as_version_7(),
    #{} = shigoto_db:query(?POOL, ~"COMMENT ON TABLE shigoto_jobs IS NULL", []),
    try
        ok = shigoto_migration:up(?POOL),
        case skips_ahead() of
            true ->
                ?assertMatch({_, true}, claim_order_index()),
                ?assertEqual(~"shigoto 8", schema_comment());
            false ->
                ?assertEqual(missing, claim_order_index()),
                ?assertEqual(null, schema_comment())
        end
    after
        ok = as_migrated()
    end.

index_exists(Name) ->
    #{rows := [#{found := Found}]} = shigoto_db:query(
        ?POOL, ~"SELECT to_regclass($1) IS NOT NULL AS found", [Name]
    ),
    Found.

test_newer_schema_is_left_alone(_Config) ->
    #{} = shigoto_db:query(?POOL, ~"COMMENT ON TABLE shigoto_jobs IS 'shigoto 999'", []),
    try
        {Migration, ClaimMs} = migrate_behind_an_archive_reader(),
        ?assertEqual(ok, Migration),
        ?assert(ClaimMs < 1000),
        ?assertEqual(~"shigoto 999", schema_comment())
    after
        #{} = shigoto_db:query(
            ?POOL, ~"COMMENT ON TABLE shigoto_jobs IS 'not a shigoto version'", []
        )
    end,
    ok = shigoto_migration:up(?POOL),
    ?assertEqual(~"shigoto 8", schema_comment()).

test_huge_schema_comment_is_not_a_version(_Config) ->
    #{} = shigoto_db:query(
        ?POOL,
        ~"DO $$ BEGIN EXECUTE format('COMMENT ON TABLE shigoto_jobs IS %L', 'shigoto ' || repeat('9', 1000000)); END $$",
        []
    ),
    ?assertEqual(ok, shigoto_migration:up(?POOL)),
    ?assertEqual(~"shigoto 8", schema_comment()).

%% A migration that cannot take its table locks at once gives up at once,
%% rather than queueing an ACCESS EXCLUSIVE request that claims wait behind.
test_migration_does_not_queue_behind_a_reader(_Config) ->
    #{} = shigoto_db:query(?POOL, ~"COMMENT ON TABLE shigoto_jobs IS 'shigoto 5'", []),
    try
        {Migration, ClaimMs} = migrate_behind_an_archive_reader(),
        ct:pal("claim latency with a migration refused its table locks: ~p ms", [ClaimMs]),
        ?assertEqual({error, lock_timeout}, Migration),
        ?assert(ClaimMs < 700)
    after
        ok = shigoto_migration:up(?POOL)
    end.

%% Short insert transactions keep shigoto_jobs locked almost all the time. A
%% migration that waits briefly for its table locks still gets them; one that
%% refuses to wait never does.
test_migration_succeeds_under_steady_writes(_Config) ->
    Stop = atomics:new(1, []),
    Writers = [spawn_link(fun() -> write_until(Stop) end) || _ <- [1, 2]],
    timer:sleep(300),
    try
        Results = [
            begin
                #{} = shigoto_db:query(?POOL, ~"COMMENT ON TABLE shigoto_jobs IS 'shigoto 5'", []),
                shigoto_migration:up(?POOL)
            end
         || _ <- lists:seq(1, 5)
        ],
        ?assertEqual([ok, ok, ok, ok, ok], Results)
    after
        atomics:put(Stop, 1, 1),
        [unlink(Writer) || Writer <- Writers],
        timer:sleep(300)
    end,
    ?assertEqual(~"shigoto 8", schema_comment()).

write_until(Stop) ->
    case atomics:get(Stop, 1) of
        1 ->
            ok;
        0 ->
            shigoto_db:transaction(?POOL, fun() ->
                #{} = shigoto_db:query(
                    ?POOL,
                    ~"INSERT INTO shigoto_jobs (queue, worker, args) VALUES ('writes', 'w', '{}')",
                    []
                ),
                #{} = shigoto_db:query(?POOL, ~"SELECT pg_sleep(0.02)", [])
            end),
            write_until(Stop)
    end.

test_comment_with_a_trailing_newline_is_not_a_version(_Config) ->
    #{} = shigoto_db:query(?POOL, ~"COMMENT ON TABLE shigoto_jobs IS E'shigoto 8\\n'", []),
    ?assertEqual(~"shigoto 8\n", schema_comment()),
    ?assertEqual(ok, shigoto_migration:up(?POOL)),
    ?assertEqual(~"shigoto 8", schema_comment()).

lock_waits() ->
    #{rows := [#{n := Waiting}]} =
        shigoto_db:query(?POOL, ~"SELECT count(*) AS n FROM pg_locks WHERE NOT granted", []),
    Waiting.

schema_comment() ->
    #{rows := [#{version := Version}]} =
        shigoto_db:query(?POOL, ~"SELECT obj_description('shigoto_jobs'::regclass) AS version", []),
    Version.

%% Runs up/1 while another connection reads shigoto_jobs_archive, and times a
%% claim made while the migration runs.
migrate_behind_an_archive_reader() ->
    {ok, _} = shigoto_repo:insert_job(?POOL, #{worker => shigoto_test_worker, args => #{}}, #{}),
    Self = self(),
    Reader = spawn_link(fun() ->
        shigoto_db:transaction(?POOL, fun() ->
            #{} = shigoto_db:query(?POOL, ~"SELECT count(*) FROM shigoto_jobs_archive", []),
            Self ! reading,
            receive
                stop -> ok
            end
        end)
    end),
    receive
        reading -> ok
    after 5000 -> ct:fail(reader_did_not_start)
    end,
    Migrator = spawn_link(fun() -> Self ! {migrated, shigoto_migration:up(?POOL)} end),
    %% The migration either waits on the reader's lock or, with nothing to
    %% migrate, is done.
    ?wait_until(not is_process_alive(Migrator) orelse lock_waits() > 0, 5000),
    Started = erlang:monotonic_time(millisecond),
    {ok, _} = shigoto_repo:claim_jobs(?POOL, ~"default", 1),
    ClaimMs = erlang:monotonic_time(millisecond) - Started,
    Migration =
        receive
            {migrated, Result} -> Result
        after 30000 -> ct:fail({migration_did_not_finish, Migrator})
        end,
    Reader ! stop,
    {Migration, ClaimMs}.

test_commit_refused_raises(_Config) ->
    #{} = shigoto_db:query(
        ?POOL,
        ~"""
        CREATE TABLE IF NOT EXISTS shigoto_deferred_probe (
          id integer, CONSTRAINT shigoto_deferred_probe_id UNIQUE (id) DEFERRABLE INITIALLY DEFERRED
        )
        """,
        []
    ),
    try
        ?assertError(
            {shigoto_db, {commit_failed, {pgsql_error, #{code := ~"23505"}}}},
            shigoto_db:transaction(?POOL, fun() ->
                #{} = shigoto_db:query(?POOL, ~"INSERT INTO shigoto_deferred_probe VALUES (1)", []),
                #{} = shigoto_db:query(?POOL, ~"INSERT INTO shigoto_deferred_probe VALUES (1)", [])
            end)
        )
    after
        #{} = shigoto_db:query(?POOL, ~"DROP TABLE shigoto_deferred_probe", [])
    end.

test_commit_unanswered_raises(_Config) ->
    ?assertError(
        {shigoto_db, {commit_unknown, {holder_died, _}}},
        shigoto_db:transaction(?POOL, fun() ->
            Holder = shigoto_db:in_transaction(?POOL),
            true = is_pid(Holder),
            exit(Holder, kill)
        end)
    ).

%% Two gigabytes of rows that arrive without a pause. A `timeout` is on the
%% whole answer, so the statement is cancelled while they are still coming,
%% and the connection goes back to the pool.
test_an_answer_still_arriving_at_its_deadline_is_cancelled(_Config) ->
    Started = erlang:monotonic_time(millisecond),
    ?assertMatch(
        {error, {pgsql_error, #{code := ~"57014"}}},
        shigoto_db:query(?POOL, long_answer(), [], #{timeout => 200})
    ),
    ?assert(erlang:monotonic_time(millisecond) - Started < 5000),
    ?assertMatch(#{rows := [#{id := 1}]}, shigoto_db:query(?POOL, ~"SELECT 1 AS id", [])).

test_a_cancelled_answer_rolls_its_transaction_back(_Config) ->
    ?assertError(
        transaction_rolled_back,
        shigoto_db:transaction(?POOL, fun() ->
            {ok, _} = shigoto_repo:insert_job(
                ?POOL, #{worker => shigoto_test_worker, args => #{}}, #{}
            ),
            {error, {pgsql_error, #{code := ~"57014"}}} =
                shigoto_db:query(?POOL, long_answer(), [], #{timeout => 200})
        end)
    ),
    ?assertEqual(0, count_jobs()).

%% A pool whose statements have a minute, and one that takes 31 seconds. The
%% transaction waited 30 for any statement and then went on without its
%% answer, while the statement went on running in front of the COMMIT.
test_a_statement_in_a_transaction_is_waited_for_until_it_ends(_Config) ->
    Pool = shigoto_patient_pool,
    {ok, _} = minato:start_pool(Pool, #{
        size => 1,
        connection => #{
            host => "localhost",
            port => shigoto_test_repo:port(),
            database => ~"shigoto_test",
            user => ~"postgres",
            password => ~"root",
            timeout => 60000
        }
    }),
    try
        ?assertMatch(
            #{rows := [#{id := 31}]},
            shigoto_db:transaction(Pool, fun() ->
                shigoto_db:query(Pool, ~"SELECT 31 AS id FROM pg_sleep(31)", [])
            end)
        )
    after
        minato:stop_pool(Pool)
    end.

%% `timeout` and `parameters` are options of a minato connection that shigoto
%% has no use for itself. The pool cancels at the `timeout` it was started
%% with, and the server knows both sessions by the name they were given.
test_a_pool_and_a_listener_are_opened_with_the_options_given(_Config) ->
    Pool = shigoto_brief_pool,
    Listener = shigoto_brief_listener,
    Connection = #{
        host => "localhost",
        port => shigoto_test_repo:listen_port(),
        database => "shigoto_test",
        user => "postgres",
        password => "root"
    },
    {ok, _} = shigoto_db:start_pool(Pool, Connection#{
        pool_size => 1,
        timeout => 200,
        parameters => #{~"application_name" => ~"shigoto_brief_pool"}
    }),
    {ok, _} = shigoto_db:start_listener(Listener, Connection#{
        parameters => #{~"application_name" => ~"shigoto_brief_listener"}
    }),
    try
        ?assertMatch(
            {error, {pgsql_error, #{code := ~"57014"}}},
            shigoto_db:query(Pool, long_answer(), [])
        ),
        ok = wait_until(fun() -> minato:listen(Listener, ~"shigoto_brief") =:= ok end),
        ?assertMatch(
            #{rows := [#{name := ~"shigoto_brief_listener"}, #{name := ~"shigoto_brief_pool"}]},
            shigoto_db:query(
                Pool,
                ~"""
                SELECT DISTINCT application_name AS name FROM pg_stat_activity
                WHERE application_name LIKE 'shigoto\_brief\_%' ORDER BY 1
                """,
                []
            )
        )
    after
        minato:stop_listener(Listener),
        minato:stop_pool(Pool)
    end.

long_answer() ->
    ~"SELECT repeat('x', 1000) AS args FROM generate_series(1, 2000000)".

%% The server chooses the names of the columns it answers with, and no atom
%% is made for one: a column nothing on this node names keeps its name.
test_a_column_no_module_names_is_answered_under_a_binary(_Config) ->
    Name = <<"shigoto_alias_", (integer_to_binary(erlang:unique_integer([positive])))/binary>>,
    ?assertError(badarg, binary_to_existing_atom(Name)),
    ?assertMatch(
        #{rows := [#{id := 1, Name := 2}]},
        shigoto_db:query(?POOL, [~"SELECT 1 AS id, 2 AS ", Name], [])
    ),
    ?assertError(badarg, binary_to_existing_atom(Name)).

test_worker_inherits_logger_metadata(_Config) ->
    register(shigoto_metadata_probe, self()),
    try
        {ok, #{id := JobId}} = shigoto_repo:insert_job(
            ?POOL,
            #{
                worker => shigoto_test_worker,
                args => #{~"action" => ~"report_metadata", ~"to" => ~"shigoto_metadata_probe"}
            },
            #{}
        ),
        {ok, [Claimed]} = shigoto_repo:claim_jobs(?POOL, ~"default", 1),
        ok = shigoto_executor:execute_sync(Claimed, ?POOL, 5000),
        receive
            {logger_metadata, Metadata} ->
                ?assertMatch(
                    #{shigoto_job_id := JobId, shigoto_worker := shigoto_test_worker}, Metadata
                )
        after 2000 -> ct:fail(no_metadata_reported)
        end
    after
        unregister(shigoto_metadata_probe)
    end.

test_insert_and_claim(_Config) ->
    {ok, Job} = shigoto_repo:insert_job(
        ?POOL,
        #{
            worker => shigoto_test_worker,
            args => #{~"action" => ~"succeed"}
        },
        #{}
    ),
    ?assertMatch(#{worker := <<"shigoto_test_worker">>}, Job),

    {ok, [Claimed]} = shigoto_repo:claim_jobs(?POOL, ~"default", 1),
    ?assertEqual(maps:get(id, Job), maps:get(id, Claimed)),
    ?assertEqual(<<"executing">>, maps:get(state, Claimed)).

test_job_execution_success(_Config) ->
    {ok, _} = shigoto_repo:insert_job(
        ?POOL,
        #{
            worker => shigoto_test_worker,
            args => #{~"action" => ~"succeed"}
        },
        #{}
    ),
    {ok, [Claimed]} = shigoto_repo:claim_jobs(?POOL, ~"default", 1),
    ok = shigoto_executor:execute_sync(Claimed, ?POOL, 5000),
    {ok, []} = shigoto_repo:claim_jobs(?POOL, ~"default", 1).

test_job_execution_failure(_Config) ->
    {ok, _} = shigoto_repo:insert_job(
        ?POOL,
        #{
            worker => shigoto_test_worker,
            args => #{~"action" => ~"fail"}
        },
        #{}
    ),
    {ok, [Claimed]} = shigoto_repo:claim_jobs(?POOL, ~"default", 1),
    {error, _} = shigoto_executor:execute_sync(Claimed, ?POOL, 5000).

test_a_lost_claim_is_reported_not_recorded(_Config) ->
    Events = [[shigoto, job, lost], [shigoto, job, completed], [shigoto, job, failed]],
    ok = telemetry:attach_many(?FUNCTION_NAME, Events, fun ?MODULE:forward/4, self()),
    try
        {ok, #{id := JobId}} = shigoto_repo:insert_job(
            ?POOL, #{worker => shigoto_test_worker, args => #{~"action" => ~"succeed"}}, #{}
        ),
        {ok, [Claimed]} = shigoto_repo:claim_jobs(?POOL, ~"default", 1),
        ok = shigoto_repo:cancel_job(?POOL, JobId),
        ?assertEqual({error, lost}, shigoto_executor:execute_sync(Claimed, ?POOL, 5000)),
        ?assertMatch({ok, #{state := ~"cancelled"}}, shigoto_repo:get_job(?POOL, JobId)),
        receive
            {telemetry, Event, Measurements, Metadata} ->
                ?assertEqual([shigoto, job, lost], Event),
                ?assertEqual(#{count => 1}, Measurements),
                ?assertMatch(#{job_id := JobId, attempt := 1, transition := completed}, Metadata)
        after 1000 -> ct:fail(lost_claim_not_reported)
        end,
        receive
            {telemetry, Other, _, _} -> ct:fail({also_reported, Other})
        after 100 -> ok
        end
    after
        telemetry:detach(?FUNCTION_NAME)
    end.

test_a_crash_is_recorded_as_class_and_reason(_Config) ->
    {ok, #{id := JobId}} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_test_worker, args => #{~"action" => ~"crash"}}, #{}
    ),
    {ok, [Claimed]} = shigoto_repo:claim_jobs(?POOL, ~"default", 1),
    ?assertMatch({error, {error, _}}, shigoto_executor:execute_sync(Claimed, ?POOL, 5000)),
    [Error] = json:decode(stored_errors(JobId)),
    ?assertMatch(#{~"error" := <<"error:", _/binary>>, ~"attempt" := 1}, Error),
    case Error of
        #{~"stacktrace" := Stack} when is_binary(Stack) ->
            ?assertNotEqual(nomatch, binary:match(Stack, ~"shigoto_test_worker"))
    end.

-doc false.
forward(Event, Measurements, Metadata, Owner) ->
    Owner ! {telemetry, Event, Measurements, Metadata},
    ok.

test_cancel_job(_Config) ->
    {ok, #{} = Job} = shigoto_repo:insert_job(
        ?POOL,
        #{
            worker => shigoto_test_worker,
            args => #{~"action" => ~"succeed"}
        },
        #{}
    ),
    ok = shigoto_repo:cancel_job(?POOL, maps:get(id, Job)),
    {ok, []} = shigoto_repo:claim_jobs(?POOL, ~"default", 1).

test_retry_job(_Config) ->
    {ok, #{} = Job} = shigoto_repo:insert_job(
        ?POOL,
        #{
            worker => shigoto_test_worker,
            args => #{~"action" => ~"succeed"}
        },
        #{}
    ),
    ok = shigoto_repo:cancel_job(?POOL, maps:get(id, Job)),
    ok = shigoto_repo:retry_job(?POOL, maps:get(id, Job)),
    {ok, [Claimed]} = shigoto_repo:claim_jobs(?POOL, ~"default", 1),
    ?assertEqual(maps:get(id, Job), maps:get(id, Claimed)).

test_drain_queue(_Config) ->
    shigoto_repo:insert_job(
        ?POOL,
        #{
            worker => shigoto_test_worker,
            args => #{~"action" => ~"succeed"}
        },
        #{}
    ),
    shigoto_repo:insert_job(
        ?POOL,
        #{
            worker => shigoto_test_worker,
            args => #{~"action" => ~"succeed"}
        },
        #{}
    ),
    ok = shigoto:drain_queue(~"default"),
    {ok, []} = shigoto_repo:claim_jobs(?POOL, ~"default", 10).

test_prune_old_jobs(_Config) ->
    {ok, _Job} = shigoto_repo:insert_job(
        ?POOL,
        #{
            worker => shigoto_test_worker,
            args => #{~"action" => ~"succeed"}
        },
        #{}
    ),
    {ok, [Claimed]} = shigoto_repo:claim_jobs(?POOL, ~"default", 1),
    ok = shigoto_repo:complete_job(?POOL, Claimed),
    {ok, Count} = shigoto_repo:prune_jobs(?POOL, 0),
    ?assert(Count >= 1).

%%----------------------------------------------------------------------
%% Unique job tests
%%----------------------------------------------------------------------

test_unique_prevents_duplicate(_Config) ->
    Unique = #{keys => [worker, args], states => [available, executing]},
    Params = #{worker => shigoto_test_worker, args => #{~"x" => 1}},
    {ok, #{} = Job1} = shigoto_repo:insert_job(?POOL, Params, #{unique => Unique}),
    {ok, {conflict, Job2}} = shigoto_repo:insert_job(?POOL, Params, #{unique => Unique}),
    ?assertEqual(maps:get(id, Job1), maps:get(id, Job2)).

test_unique_different_args_allowed(_Config) ->
    Unique = #{keys => [worker, args]},
    {ok, #{} = Job1} = shigoto_repo:insert_job(
        ?POOL,
        #{worker => shigoto_test_worker, args => #{~"x" => 1}},
        #{unique => Unique}
    ),
    {ok, #{} = Job2} = shigoto_repo:insert_job(
        ?POOL,
        #{worker => shigoto_test_worker, args => #{~"x" => 2}},
        #{unique => Unique}
    ),
    ?assertNotEqual(maps:get(id, Job1), maps:get(id, Job2)).

test_unique_period_expiry(_Config) ->
    Unique = #{keys => [worker, args], period => 1},
    Params = #{worker => shigoto_test_worker, args => #{~"x" => 1}},
    {ok, #{} = Job1} = shigoto_repo:insert_job(?POOL, Params, #{unique => Unique}),
    {ok, #{} = Job2} = ?wait_match(
        {ok, #{}}, shigoto_repo:insert_job(?POOL, Params, #{unique => Unique}), 3000
    ),
    ?assertNotEqual(maps:get(id, Job1), maps:get(id, Job2)).

test_unique_states_filter(_Config) ->
    %% Only check available state
    Unique = #{keys => [worker, args], states => [available]},
    Params = #{worker => shigoto_test_worker, args => #{~"x" => 1}},
    {ok, #{} = Job1} = shigoto_repo:insert_job(?POOL, Params, #{unique => Unique}),
    %% Complete the job so it's no longer in 'available' state
    {ok, [Claimed]} = shigoto_repo:claim_jobs(?POOL, ~"default", 1),
    shigoto_repo:complete_job(?POOL, maps:get(id, Claimed)),
    %% Now insert again — should succeed since completed is not in states
    {ok, #{} = Job2} = shigoto_repo:insert_job(?POOL, Params, #{unique => Unique}),
    ?assertNotEqual(maps:get(id, Job1), maps:get(id, Job2)).

test_unique_replace_fields(_Config) ->
    Unique = #{keys => [worker, args], replace => [priority]},
    Params = #{worker => shigoto_test_worker, args => #{~"x" => 1}, priority => 1},
    {ok, #{} = Job1} = shigoto_repo:insert_job(?POOL, Params, #{unique => Unique}),
    ?assertEqual(1, maps:get(priority, Job1)),
    %% Insert again with different priority — should update
    Params2 = Params#{priority => 10},
    {ok, {conflict, Updated}} = shigoto_repo:insert_job(?POOL, Params2, #{unique => Unique}),
    ?assertEqual(maps:get(id, Job1), maps:get(id, Updated)),
    ?assertEqual(10, maps:get(priority, Updated)).

%% The replace finds the job while it is still waiting, then waits for its row:
%% the job completes in a transaction that holds the row until the replace has
%% run into it.
test_replace_leaves_a_job_that_finished_meanwhile(_Config) ->
    Unique = #{keys => [worker], replace => [args]},
    Params = #{worker => shigoto_test_worker, args => #{~"x" => 1}},
    {ok, #{id := Id}} = shigoto_repo:insert_job(?POOL, Params, #{unique => Unique}),
    Self = self(),
    shigoto_db:transaction(?POOL, fun() ->
        #{num_rows := 1} = shigoto_db:query(
            ?POOL, ~"UPDATE shigoto_jobs SET state = 'completed' WHERE id = $1", [Id]
        ),
        _ = spawn_link(fun() ->
            Self !
                {inserted,
                    shigoto_repo:insert_job(?POOL, Params#{args => #{~"x" => 2}}, #{
                        unique => Unique
                    })}
        end),
        ok = wait_until(fun() -> lock_waiters() >= 1 end)
    end),
    Inserted =
        receive
            {inserted, Answer} -> Answer
        after 5000 -> ct:fail(insert_never_answered)
        end,
    ?assertMatch({ok, #{state := ~"available"}}, Inserted),
    {ok, #{id := NewId, args := NewArgs}} = Inserted,
    ?assertNotEqual(Id, NewId),
    ?assertEqual(#{~"x" => 2}, json:decode(NewArgs)),
    {ok, #{state := ~"completed", args := OldArgs}} = shigoto_repo:get_job(?POOL, Id),
    ?assertEqual(#{~"x" => 1}, json:decode(OldArgs)).

%% The archive pass copies finished jobs and deletes them. A job that finishes
%% between the two must still be in one of the tables afterwards. The trigger
%% finishes the job right after the copy, as its own node could.
test_a_job_ending_during_the_archive_pass_is_not_lost(_Config) ->
    {ok, #{id := Id}} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_test_worker, args => #{}}, #{}
    ),
    {ok, [_Claimed]} = shigoto_repo:claim_jobs(?POOL, ~"default", 1),
    #{} = shigoto_db:query(
        ?POOL,
        ~"""
        CREATE OR REPLACE FUNCTION shigoto_test_finish() RETURNS trigger AS $$
        BEGIN
          UPDATE shigoto_jobs SET state = 'completed' WHERE state = 'executing';
          RETURN NULL;
        END
        $$ LANGUAGE plpgsql
        """,
        []
    ),
    #{} = shigoto_db:query(
        ?POOL,
        ~"""
        CREATE TRIGGER shigoto_test_finish AFTER INSERT ON shigoto_jobs_archive
        FOR EACH STATEMENT EXECUTE FUNCTION shigoto_test_finish()
        """,
        []
    ),
    try
        ?assertMatch({ok, _}, shigoto_repo:archive_jobs(?POOL, 0))
    after
        #{} = shigoto_db:query(
            ?POOL, ~"DROP TRIGGER IF EXISTS shigoto_test_finish ON shigoto_jobs_archive", []
        ),
        #{} = shigoto_db:query(?POOL, ~"DROP FUNCTION IF EXISTS shigoto_test_finish()", [])
    end,
    #{rows := [#{kept := Kept}]} = shigoto_db:query(
        ?POOL,
        ~"""
        SELECT (SELECT count(*) FROM shigoto_jobs WHERE id = $1)
          + (SELECT count(*) FROM shigoto_jobs_archive WHERE id = $1) AS kept
        """,
        [Id]
    ),
    ?assertEqual(1, Kept).

lock_waiters() ->
    #{rows := [#{waiting := Waiting}]} = shigoto_db:query(
        ?POOL, ~"SELECT count(*) AS waiting FROM pg_locks WHERE NOT granted", []
    ),
    Waiting.

wait_until(Check) ->
    ?wait_until(Check(), 5000).

test_unique_worker_callback(_Config) ->
    %% shigoto_unique_worker defines unique/0
    Params = #{worker => shigoto_unique_worker, args => #{~"a" => 1}},
    {ok, #{} = Job1} = shigoto_repo:insert_job(?POOL, Params, #{}),
    {ok, {conflict, Job2}} = shigoto_repo:insert_job(?POOL, Params, #{}),
    ?assertEqual(maps:get(id, Job1), maps:get(id, Job2)).

test_unique_opts_override(_Config) ->
    %% shigoto_unique_worker defines unique/0 with period=300
    %% Override with period=1 via opts
    Params = #{worker => shigoto_unique_worker, args => #{~"a" => 1}},
    Unique = #{keys => [worker, args], period => 1},
    {ok, #{} = Job1} = shigoto_repo:insert_job(?POOL, Params, #{unique => Unique}),
    {ok, #{} = Job2} = ?wait_match(
        {ok, #{}}, shigoto_repo:insert_job(?POOL, Params, #{unique => Unique}), 3000
    ),
    ?assertNotEqual(maps:get(id, Job1), maps:get(id, Job2)).

test_unique_different_queues_allowed(_Config) ->
    %% shigoto_unique_queue_worker uses keys => [worker, queue]
    Params1 = #{worker => shigoto_unique_queue_worker, args => #{}, queue => ~"queue_a"},
    Params2 = #{worker => shigoto_unique_queue_worker, args => #{}, queue => ~"queue_b"},
    {ok, #{} = Job1} = shigoto_repo:insert_job(?POOL, Params1, #{}),
    {ok, #{} = Job2} = shigoto_repo:insert_job(?POOL, Params2, #{}),
    ?assertNotEqual(maps:get(id, Job1), maps:get(id, Job2)).

test_unique_key_stored(_Config) ->
    Unique = #{keys => [worker, args]},
    Params = #{worker => shigoto_test_worker, args => #{~"x" => 1}},
    {ok, #{} = Job} = shigoto_repo:insert_job(?POOL, Params, #{unique => Unique}),
    ?assertNotEqual(null, maps:get(unique_key, Job)).

test_replace_args_stay_encrypted(_Config) ->
    Secret = ~"191212121212",
    Unique = #{keys => [worker], replace => [args]},
    Params = #{worker => shigoto_test_worker, args => #{~"ssn" => Secret}},
    with_encryption(fun() ->
        {ok, #{} = Job} = shigoto_repo:insert_job(?POOL, Params, #{unique => Unique}),
        ?assertMatch(<<"\"enc:", _/binary>>, stored_args(maps:get(id, Job))),
        %% The conflict path rewrites args; it must not write them in the clear.
        {ok, {conflict, _}} = shigoto_repo:insert_job(?POOL, Params, #{unique => Unique}),
        Stored = stored_args(maps:get(id, Job)),
        ?assertEqual(nomatch, binary:match(Stored, Secret)),
        ?assertMatch(<<"\"enc:", _/binary>>, Stored)
    end).

test_error_stacktrace_redacts_args(_Config) ->
    Secret = ~"191212121212",
    Args = #{~"ssn" => Secret},
    with_encryption(fun() ->
        {ok, #{} = Job} = shigoto_repo:insert_job(
            ?POOL, #{worker => shigoto_test_worker, args => Args}, #{}
        ),
        {ok, [Claimed]} = shigoto_repo:claim_jobs(?POOL, ~"default", 1),
        %% The {Class, Reason, Stack} shape the executor hands to fail_job when a
        %% worker's perform/1 has no matching clause: frame 1 holds the args.
        Fun = fun(#{~"absent" := _}) -> ok end,
        Err =
            try
                Fun(Args)
            catch
                C:R:St -> {C, R, St}
            end,
        ok = shigoto_repo:fail_job(?POOL, Claimed, Err, 60),
        Errors = stored_errors(maps:get(id, Job)),
        ?assertEqual(nomatch, binary:match(Errors, Secret))
    end).

test_unique_concurrent_insert(_Config) ->
    Unique = #{keys => [worker, args]},
    Params = #{worker => shigoto_test_worker, args => #{~"concurrent" => true}},
    Self = self(),
    Insert = fun() ->
        Result = shigoto_repo:insert_job(?POOL, Params, #{unique => Unique}),
        Self ! {done, self(), Result}
    end,
    Pid1 = spawn(Insert),
    Pid2 = spawn(Insert),
    R1 =
        receive
            {done, Pid1, Res1} -> Res1
        after 5000 -> timeout
        end,
    R2 =
        receive
            {done, Pid2, Res2} -> Res2
        after 5000 -> timeout
        end,
    %% One should be {ok, Job} and the other {ok, {conflict, Job}}
    Results = [R1, R2],
    Inserts = [R || {ok, M} = R <- Results, is_map(M)],
    Conflicts = [R || {ok, {conflict, _}} = R <- Results],
    ?assertEqual(1, length(Inserts)),
    ?assertEqual(1, length(Conflicts)).

test_non_unique_has_null_key(_Config) ->
    %% Non-unique jobs should have null unique_key
    Params = #{worker => shigoto_test_worker, args => #{~"action" => ~"succeed"}},
    {ok, #{} = Job} = shigoto_repo:insert_job(?POOL, Params, #{}),
    ?assertEqual(null, maps:get(unique_key, Job)).

%%----------------------------------------------------------------------
%% Snooze tests
%%----------------------------------------------------------------------

test_snooze_job(_Config) ->
    {ok, _} = shigoto_repo:insert_job(
        ?POOL,
        #{worker => shigoto_snooze_worker, args => #{}},
        #{}
    ),
    {ok, [Claimed]} = shigoto_repo:claim_jobs(?POOL, ~"default", 1),
    {snooze, 60} = shigoto_executor:execute_sync(Claimed, ?POOL, 5000),
    %% Job should be back to available but scheduled in the future
    {ok, []} = shigoto_repo:claim_jobs(?POOL, ~"default", 1).

%%----------------------------------------------------------------------
%% Timeout tests
%%----------------------------------------------------------------------

test_cancel_executing_job(_Config) ->
    %% Create ETS table and start executor supervisor for this test
    {ok, SupPid} = shigoto_executor_sup:start_link(),
    {ok, #{} = Job} = shigoto_repo:insert_job(
        ?POOL,
        #{worker => shigoto_timeout_worker, args => #{}},
        #{}
    ),
    JobId = maps:get(id, Job),
    {ok, [Claimed]} = shigoto_repo:claim_jobs(?POOL, ~"default", 1),
    %% Start async executor
    {ok, ExecPid} = shigoto_executor_sup:start_executor(Claimed, ?POOL, self()),
    ExecRef = monitor(process, ExecPid),
    ?wait_until(shigoto_executor:running(JobId) =/= [], 2000),
    %% Cancel while executing — should kill the executor and update DB
    ok = shigoto:cancel(?POOL, JobId),
    receive
        {'DOWN', ExecRef, process, ExecPid, _} -> ok
    after 2000 -> ct:fail(executor_not_stopped)
    end,
    %% Cleanup
    unlink(SupPid),
    exit(SupPid, shutdown).

test_job_timeout(_Config) ->
    %% shigoto_timeout_worker has timeout() -> 500 but sleeps 5s
    {ok, _} = shigoto_repo:insert_job(
        ?POOL,
        #{worker => shigoto_timeout_worker, args => #{}},
        #{}
    ),
    {ok, [Claimed]} = shigoto_repo:claim_jobs(?POOL, ~"default", 1),
    {error, timeout} = shigoto_executor:execute_sync(Claimed, ?POOL, 500).

%%----------------------------------------------------------------------
%% Worker config tests
%%----------------------------------------------------------------------

test_worker_defaults_applied(_Config) ->
    %% shigoto_configured_worker defines max_attempts=7, queue=priority_queue, priority=5
    {ok, #{} = Job} = shigoto_repo:insert_job(
        ?POOL,
        #{worker => shigoto_configured_worker, args => #{}},
        #{}
    ),
    ?assertEqual(7, maps:get(max_attempts, Job)),
    ?assertEqual(<<"priority_queue">>, maps:get(queue, Job)),
    ?assertEqual(5, maps:get(priority, Job)).

test_worker_defaults_overridden(_Config) ->
    %% Per-insert params override worker defaults
    {ok, #{} = Job} = shigoto_repo:insert_job(
        ?POOL,
        #{
            worker => shigoto_configured_worker,
            args => #{},
            max_attempts => 1,
            queue => ~"custom",
            priority => 99
        },
        #{}
    ),
    ?assertEqual(1, maps:get(max_attempts, Job)),
    ?assertEqual(<<"custom">>, maps:get(queue, Job)),
    ?assertEqual(99, maps:get(priority, Job)).

test_worker_defaults_partial(_Config) ->
    %% Worker without optional callbacks uses system defaults
    {ok, #{} = Job} = shigoto_repo:insert_job(
        ?POOL,
        #{worker => shigoto_test_worker, args => #{}},
        #{}
    ),
    ?assertEqual(3, maps:get(max_attempts, Job)),
    ?assertEqual(<<"default">>, maps:get(queue, Job)),
    ?assertEqual(0, maps:get(priority, Job)).

test_transaction_commit(_Config) ->
    Result = shigoto:transaction(fun() ->
        {ok, _} = shigoto:insert(#{worker => shigoto_test_worker, args => #{~"n" => 1}}),
        {ok, _} = shigoto:insert(#{worker => shigoto_test_worker, args => #{~"n" => 2}}),
        done
    end),
    ?assertEqual(done, Result),
    ?assertEqual(2, count_jobs()).

test_transaction_rollback(_Config) ->
    ?assertError(
        boom,
        shigoto:transaction(fun() ->
            {ok, _} = shigoto:insert(#{worker => shigoto_test_worker, args => #{~"n" => 1}}),
            erlang:error(boom)
        end)
    ),
    ?assertEqual(0, count_jobs()).

test_transaction_telemetry_deferred(_Config) ->
    Handler = {?MODULE, telemetry_deferred},
    ok = telemetry:attach(
        Handler,
        [shigoto, job, inserted],
        fun(_Event, _Measure, Meta, Pid) when is_pid(Pid) -> Pid ! {job_inserted, Meta} end,
        self()
    ),
    try
        %% Rolled-back inserts must not emit telemetry.
        try
            shigoto:transaction(fun() ->
                {ok, _} = shigoto:insert(#{worker => shigoto_test_worker, args => #{}}),
                erlang:error(boom)
            end)
        catch
            error:boom -> ok
        end,
        ?assertEqual(
            timeout,
            receive
                {job_inserted, _} -> got
            after 200 -> timeout
            end
        ),
        %% Committed inserts emit once, after commit.
        done = shigoto:transaction(fun() ->
            {ok, _} = shigoto:insert(#{worker => shigoto_test_worker, args => #{}}),
            done
        end),
        ?assertMatch(
            {job_inserted, _},
            receive
                M -> M
            after 1000 -> timeout
            end
        )
    after
        telemetry:detach(Handler)
    end.

test_insert_conflict_no_crash(_Config) ->
    Unique = #{keys => [worker, args], states => [available], period => infinity},
    Params = #{worker => shigoto_test_worker, args => #{~"id" => 1}},
    {ok, Job} = shigoto:insert(Params, #{unique => Unique}),
    ?assert(is_map(Job)),
    ?assertMatch({ok, {conflict, _}}, shigoto:insert(Params, #{unique => Unique})),
    ?assertEqual(1, count_jobs()).

test_transaction_commit_rollback_no_telemetry(_Config) ->
    Handler = {?MODULE, commit_rollback},
    ok = telemetry:attach(
        Handler,
        [shigoto, job, inserted],
        fun(_Event, _Measure, Meta, Pid) when is_pid(Pid) -> Pid ! {job_inserted, Meta} end,
        self()
    ),
    try
        ?assertError(
            transaction_rolled_back,
            shigoto:transaction(fun() ->
                {ok, _} = shigoto:insert(#{worker => shigoto_test_worker, args => #{}}),
                {error, _} = shigoto_db:query(?POOL, ~"select 1/0", []),
                done
            end)
        ),
        ?assertEqual(0, count_jobs()),
        ?assertEqual(
            timeout,
            receive
                {job_inserted, _} -> got
            after 200 -> timeout
            end
        )
    after
        telemetry:detach(Handler)
    end.

test_transaction_nested(_Config) ->
    Handler = {?MODULE, nested},
    ok = telemetry:attach(
        Handler,
        [shigoto, job, inserted],
        fun(_Event, _Measure, _Meta, Pid) when is_pid(Pid) -> Pid ! job_inserted end,
        self()
    ),
    try
        ok = shigoto:transaction(fun() ->
            {ok, _} = shigoto:insert(#{worker => shigoto_test_worker, args => #{~"n" => 1}}),
            ok = shigoto:transaction(fun() ->
                {ok, _} = shigoto:insert(#{worker => shigoto_test_worker, args => #{~"n" => 2}}),
                ok
            end)
        end),
        ?assertEqual(2, count_jobs()),
        ?assertEqual(2, drain_inserted(0))
    after
        telemetry:detach(Handler)
    end.

test_transaction_pool_option(_Config) ->
    Pool2 = start_pool2(),
    ok = shigoto:transaction(
        fun() ->
            {ok, _} = shigoto:insert(#{worker => shigoto_test_worker, args => #{~"p" => 2}}),
            ok
        end,
        #{pool => Pool2}
    ),
    ?assertEqual(1, count_jobs()),
    cleanup_jobs(),
    %% Rolling back the transaction on Pool2 must discard the insert. If insert had
    %% resolved the default pool instead of the transaction's, it could not
    %% participate in Pool2's transaction and the row would survive.
    ?assertError(
        rollback_marker,
        shigoto:transaction(
            fun() ->
                {ok, _} = shigoto:insert(#{worker => shigoto_test_worker, args => #{}}),
                error(rollback_marker)
            end,
            #{pool => Pool2}
        )
    ),
    ?assertEqual(0, count_jobs()).

test_prune_archive(_Config) ->
    {ok, _Job} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_test_worker, args => #{}}, #{}
    ),
    {ok, [Claimed]} = shigoto_repo:claim_jobs(?POOL, ~"default", 1),
    ok = shigoto_repo:complete_job(?POOL, Claimed),
    {ok, _} = shigoto_repo:archive_jobs(?POOL, 0),
    ?assertEqual(1, count_archive()),
    %% A just-archived row is within the retention window and must survive.
    {ok, 0} = shigoto_repo:prune_archive(?POOL, 90),
    ?assertEqual(1, count_archive()),
    %% With a zero-day window it is past retention and deleted.
    {ok, 1} = shigoto_repo:prune_archive(?POOL, 0),
    ?assertEqual(0, count_archive()).

%%----------------------------------------------------------------------
%% Pool-less API tests
%%----------------------------------------------------------------------

test_cancel_no_pool(_Config) ->
    {ok, #{} = Job} = shigoto:insert(#{
        worker => shigoto_test_worker, args => #{~"action" => ~"succeed"}
    }),
    ok = shigoto:cancel(maps:get(id, Job)),
    {ok, []} = shigoto_repo:claim_jobs(?POOL, ~"default", 1).

test_cancel_by_no_pool(_Config) ->
    {ok, _} = shigoto:insert(#{worker => shigoto_test_worker, args => #{~"action" => ~"succeed"}}),
    {ok, _} = shigoto:insert(#{worker => shigoto_test_worker, args => #{~"action" => ~"succeed"}}),
    {ok, Count} = shigoto:cancel_by(#{worker => shigoto_test_worker}),
    ?assertEqual(2, Count),
    {ok, []} = shigoto_repo:claim_jobs(?POOL, ~"default", 10).

test_retry_no_pool(_Config) ->
    {ok, #{} = Job} = shigoto:insert(#{
        worker => shigoto_test_worker, args => #{~"action" => ~"succeed"}
    }),
    JobId = maps:get(id, Job),
    ok = shigoto:cancel(JobId),
    ok = shigoto:retry(JobId),
    {ok, [Claimed]} = shigoto_repo:claim_jobs(?POOL, ~"default", 1),
    ?assertEqual(JobId, maps:get(id, Claimed)).

test_retry_by_no_pool(_Config) ->
    {ok, _} = shigoto:insert(#{worker => shigoto_test_worker, args => #{~"action" => ~"succeed"}}),
    {ok, _} = shigoto:cancel_by(#{worker => shigoto_test_worker}),
    {ok, Count} = shigoto:retry_by(#{worker => shigoto_test_worker}),
    ?assertEqual(1, Count),
    {ok, [_]} = shigoto_repo:claim_jobs(?POOL, ~"default", 10).

test_cancel_by_in_transaction(_Config) ->
    ok = shigoto:transaction(fun() ->
        {ok, _} = shigoto:insert(#{
            worker => shigoto_test_worker, args => #{~"action" => ~"succeed"}
        }),
        {ok, 1} = shigoto:cancel_by(#{worker => shigoto_test_worker}),
        ok
    end),
    {ok, []} = shigoto_repo:claim_jobs(?POOL, ~"default", 10).

%%----------------------------------------------------------------------
%% Global concurrency tests
%%----------------------------------------------------------------------

test_global_concurrency_single_admitted(_Config) ->
    %% Off-by-one regression: a single claimed job is at exactly the limit
    %% (its own row is already 'executing'), so it must be admitted, not snoozed.
    {ok, _} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_global_conc_worker, args => #{~"n" => 1}}, #{}
    ),
    {ok, [Claimed]} = shigoto_repo:claim_jobs(?POOL, ~"default", 1),
    ?assertEqual(
        ok, shigoto_resilience:check_global_concurrency(shigoto_global_conc_worker, Claimed)
    ).

test_global_concurrency_admits_one_of_two(_Config) ->
    %% Livelock regression: two jobs claimed concurrently (both 'executing')
    %% under a limit of 1 must resolve to exactly one admitted and one snoozed,
    %% never both snoozed (which would oscillate available -> executing -> snooze).
    {ok, _} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_global_conc_worker, args => #{~"n" => 1}}, #{}
    ),
    {ok, _} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_global_conc_worker, args => #{~"n" => 2}}, #{}
    ),
    {ok, Claimed} = shigoto_repo:claim_jobs(?POOL, ~"default", 2),
    ?assertEqual(2, length(Claimed)),
    Results = [
        shigoto_resilience:check_global_concurrency(shigoto_global_conc_worker, J)
     || J <- Claimed
    ],
    Admitted = [R || R <- Results, R =:= ok],
    Snoozed = [R || R <- Results, is_tuple(R) andalso element(1, R) =:= snooze],
    ?assertEqual(1, length(Admitted)),
    ?assertEqual(1, length(Snoozed)).

test_global_concurrency_admits_two_of_three(_Config) ->
    %% Boundary at limit > 1: three jobs claimed under a limit of 2 must resolve
    %% to exactly two admitted and one snoozed.
    [
        shigoto_repo:insert_job(
            ?POOL, #{worker => shigoto_global_conc2_worker, args => #{~"n" => N}}, #{}
        )
     || N <- [1, 2, 3]
    ],
    {ok, Claimed} = shigoto_repo:claim_jobs(?POOL, ~"default", 3),
    ?assertEqual(3, length(Claimed)),
    Results = [
        shigoto_resilience:check_global_concurrency(shigoto_global_conc2_worker, J)
     || J <- Claimed
    ],
    Admitted = [R || R <- Results, R =:= ok],
    Snoozed = [R || R <- Results, is_tuple(R) andalso element(1, R) =:= snooze],
    ?assertEqual(2, length(Admitted)),
    ?assertEqual(1, length(Snoozed)).

%%----------------------------------------------------------------------
%% Stager tests
%%----------------------------------------------------------------------

test_stager_surfaces_due_queue(_Config) ->
    {ok, #{} = Job} = shigoto_repo:insert_job(
        ?POOL,
        #{
            worker => shigoto_test_worker,
            args => #{},
            queue => ~"soon",
            scheduled_at => seconds_from_now(3600)
        },
        #{}
    ),
    {ok, Before} = shigoto_stager:due_queues(?POOL),
    ?assertNot(lists:member(~"soon", Before)),
    %% Become due against the database clock rather than sleeping out a margin
    %% the CI host is free to overshoot.
    #{command := update} = shigoto_db:query(
        ?POOL,
        ~"UPDATE shigoto_jobs SET scheduled_at = now() - interval '1 second' WHERE id = $1",
        [maps:get(id, Job)]
    ),
    {ok, After} = shigoto_stager:due_queues(?POOL),
    ?assert(lists:member(~"soon", After)).

test_stager_surfaces_a_due_retry(_Config) ->
    {ok, #{id := JobId}} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_test_worker, args => #{}, queue => ~"retried"}, #{}
    ),
    {ok, [Claimed]} = shigoto_repo:claim_jobs(?POOL, ~"retried", 1),
    ok = shigoto_repo:fail_job(?POOL, Claimed, boom, 3600),
    {ok, Waiting} = shigoto_stager:due_queues(?POOL),
    ?assertNot(lists:member(~"retried", Waiting)),
    #{command := update} = shigoto_db:query(
        ?POOL,
        ~"UPDATE shigoto_jobs SET scheduled_at = now() - interval '1 second' WHERE id = $1",
        [JobId]
    ),
    {ok, Due} = shigoto_stager:due_queues(?POOL),
    ?assert(lists:member(~"retried", Due)).

test_stager_ignores_not_yet_due(_Config) ->
    {ok, _} = shigoto_repo:insert_job(
        ?POOL,
        #{worker => shigoto_test_worker, args => #{}, queue => ~"ready"},
        #{}
    ),
    {ok, _} = shigoto_repo:insert_job(
        ?POOL,
        #{
            worker => shigoto_test_worker,
            args => #{},
            queue => ~"later",
            scheduled_at => seconds_from_now(3600)
        },
        #{}
    ),
    {ok, Queues} = shigoto_stager:due_queues(?POOL),
    ?assert(lists:member(~"ready", Queues)),
    ?assertNot(lists:member(~"later", Queues)).

test_stager_stage_once_fails_soft(_Config) ->
    {ok, _} = shigoto_repo:insert_job(
        ?POOL,
        #{worker => shigoto_test_worker, args => #{}, queue => ~"stager_once"},
        #{}
    ),
    ?assertEqual(ok, shigoto_stager:stage_once()).

%%----------------------------------------------------------------------
%% Workflow context (result passing) tests
%%----------------------------------------------------------------------

test_result_stored_on_ok_tuple(_Config) ->
    {ok, #{} = Job} = shigoto_repo:insert_job(
        ?POOL,
        #{worker => shigoto_result_worker, args => #{~"action" => ~"produce", ~"value" => 42}},
        #{}
    ),
    {ok, [Claimed]} = shigoto_repo:claim_jobs(?POOL, ~"default", 1),
    ok = shigoto_executor:execute_sync(Claimed, ?POOL, 5000),
    ?assertEqual(#{~"produced" => 42}, get_result(maps:get(id, Job))).

test_plain_ok_stores_null(_Config) ->
    %% A worker returning plain `ok` must still complete and store a null result.
    {ok, #{} = Job} = shigoto_repo:insert_job(
        ?POOL,
        #{worker => shigoto_result_worker, args => #{~"action" => ~"plain_ok"}},
        #{}
    ),
    {ok, [Claimed]} = shigoto_repo:claim_jobs(?POOL, ~"default", 1),
    ok = shigoto_executor:execute_sync(Claimed, ?POOL, 5000),
    ?assertEqual(null, get_result(maps:get(id, Job))),
    {ok, []} = shigoto_repo:claim_jobs(?POOL, ~"default", 1).

test_deps_results_passed_to_dependent(_Config) ->
    {ok, #{} = Parent} = shigoto_repo:insert_job(
        ?POOL,
        #{worker => shigoto_result_worker, args => #{~"action" => ~"produce", ~"value" => 7}},
        #{}
    ),
    ParentId = maps:get(id, Parent),
    {ok, #{} = Child} = shigoto_repo:insert_job(
        ?POOL,
        #{
            worker => shigoto_result_worker,
            args => #{~"action" => ~"consume"},
            depends_on => [ParentId]
        },
        #{}
    ),
    ChildId = maps:get(id, Child),
    %% Child is gated until the parent completes.
    {ok, [Claimed1]} = shigoto_repo:claim_jobs(?POOL, ~"default", 10),
    ?assertEqual(ParentId, maps:get(id, Claimed1)),
    ok = shigoto_executor:execute_sync(Claimed1, ?POOL, 5000),
    %% Now the child is claimable and sees the parent's result.
    {ok, [Claimed2]} = shigoto_repo:claim_jobs(?POOL, ~"default", 10),
    ?assertEqual(ChildId, maps:get(id, Claimed2)),
    ok = shigoto_executor:execute_sync(Claimed2, ?POOL, 5000),
    ?assertEqual(#{~"got" => #{~"produced" => 7}}, get_result(ChildId)).

test_deps_results_null_for_plain_ok_predecessor(_Config) ->
    {ok, #{} = Parent} = shigoto_repo:insert_job(
        ?POOL,
        #{worker => shigoto_result_worker, args => #{~"action" => ~"plain_ok"}},
        #{}
    ),
    ParentId = maps:get(id, Parent),
    {ok, #{} = Child} = shigoto_repo:insert_job(
        ?POOL,
        #{
            worker => shigoto_result_worker,
            args => #{~"action" => ~"consume"},
            depends_on => [ParentId]
        },
        #{}
    ),
    ChildId = maps:get(id, Child),
    {ok, [Claimed1]} = shigoto_repo:claim_jobs(?POOL, ~"default", 10),
    ok = shigoto_executor:execute_sync(Claimed1, ?POOL, 5000),
    {ok, [Claimed2]} = shigoto_repo:claim_jobs(?POOL, ~"default", 10),
    ?assertEqual(ChildId, maps:get(id, Claimed2)),
    ok = shigoto_executor:execute_sync(Claimed2, ?POOL, 5000),
    ?assertEqual(#{~"got" => null}, get_result(ChildId)).

test_deps_results_integer_key(_Config) ->
    {ok, #{} = Parent} = shigoto_repo:insert_job(
        ?POOL,
        #{worker => shigoto_result_worker, args => #{~"action" => ~"produce", ~"value" => 9}},
        #{}
    ),
    ParentId = maps:get(id, Parent),
    {ok, #{} = Child} = shigoto_repo:insert_job(
        ?POOL,
        #{
            worker => shigoto_result_worker,
            args => #{~"action" => ~"consume_keyed", ~"parent" => ParentId},
            depends_on => [ParentId]
        },
        #{}
    ),
    ChildId = maps:get(id, Child),
    {ok, [Claimed1]} = shigoto_repo:claim_jobs(?POOL, ~"default", 10),
    ok = shigoto_executor:execute_sync(Claimed1, ?POOL, 5000),
    {ok, [Claimed2]} = shigoto_repo:claim_jobs(?POOL, ~"default", 10),
    ?assertEqual(ChildId, maps:get(id, Claimed2)),
    ok = shigoto_executor:execute_sync(Claimed2, ?POOL, 5000),
    ?assertEqual(#{~"got" => #{~"produced" => 9}}, get_result(ChildId)).

test_deps_results_fan_in(_Config) ->
    {ok, #{} = P1} = shigoto_repo:insert_job(
        ?POOL,
        #{worker => shigoto_result_worker, args => #{~"action" => ~"produce", ~"value" => 1}},
        #{}
    ),
    {ok, #{} = P2} = shigoto_repo:insert_job(
        ?POOL,
        #{worker => shigoto_result_worker, args => #{~"action" => ~"produce", ~"value" => 2}},
        #{}
    ),
    P1Id = maps:get(id, P1),
    P2Id = maps:get(id, P2),
    {ok, #{} = Child} = shigoto_repo:insert_job(
        ?POOL,
        #{
            worker => shigoto_result_worker,
            args => #{~"action" => ~"consume_count"},
            depends_on => [P1Id, P2Id]
        },
        #{}
    ),
    ChildId = maps:get(id, Child),
    {ok, Parents} = shigoto_repo:claim_jobs(?POOL, ~"default", 10),
    [ok = shigoto_executor:execute_sync(J, ?POOL, 5000) || J <- Parents],
    {ok, [Claimed]} = shigoto_repo:claim_jobs(?POOL, ~"default", 10),
    ?assertEqual(ChildId, maps:get(id, Claimed)),
    ok = shigoto_executor:execute_sync(Claimed, ?POOL, 5000),
    ?assertEqual(#{~"count" => 2}, get_result(ChildId)).

%%----------------------------------------------------------------------
%% Helpers
%%----------------------------------------------------------------------

stored_args(JobId) ->
    case shigoto_db:query(?POOL, ~"SELECT args FROM shigoto_jobs WHERE id = $1", [JobId]) of
        #{rows := [#{args := Args}]} when is_binary(Args) -> Args
    end.

stored_errors(JobId) ->
    case shigoto_db:query(?POOL, ~"SELECT errors::text FROM shigoto_jobs WHERE id = $1", [JobId]) of
        #{rows := [#{errors := Errors}]} when is_binary(Errors) -> Errors
    end.

with_encryption(Fun) ->
    Saved = application:get_env(shigoto, encryption_key),
    application:set_env(shigoto, encryption_key, crypto:strong_rand_bytes(32)),
    try
        Fun()
    after
        case Saved of
            undefined -> application:unset_env(shigoto, encryption_key);
            {ok, Old} -> application:set_env(shigoto, encryption_key, Old)
        end
    end.

seconds_from_now(Seconds) ->
    Secs = calendar:datetime_to_gregorian_seconds(calendar:universal_time()),
    calendar:gregorian_seconds_to_datetime(Secs + Seconds).

get_result(JobId) ->
    #{rows := [#{result := Result}]} = shigoto_db:query(
        ?POOL, ~"SELECT result FROM shigoto_jobs WHERE id = $1", [JobId]
    ),
    case Result of
        null -> null;
        Bin when is_binary(Bin) -> json:decode(Bin)
    end.

drain_inserted(N) ->
    receive
        job_inserted -> drain_inserted(N + 1)
    after 300 -> N
    end.

start_pool2() ->
    Pool2 = shigoto_test_pool2,
    case
        shigoto_db:start_pool(Pool2, #{
            host => "localhost",
            port => shigoto_test_repo:port(),
            database => "shigoto_test",
            user => "postgres",
            password => "root",
            pool_size => 2
        })
    of
        {ok, _} -> ok;
        {error, {already_started, _}} -> ok
    end,
    Pool2.

cleanup_jobs() ->
    shigoto_db:query(?POOL, ~"DELETE FROM shigoto_jobs", []),
    shigoto_db:query(?POOL, ~"DELETE FROM shigoto_jobs_archive", []),
    ok.

count_jobs() ->
    count(~"SELECT count(*) AS count FROM shigoto_jobs").

count_archive() ->
    count(~"SELECT count(*) AS count FROM shigoto_jobs_archive").

count(SQL) ->
    #{rows := [#{count := N}]} = shigoto_db:query(?POOL, SQL, []),
    N.
