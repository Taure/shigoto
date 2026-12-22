-module(shigoto_core_SUITE).
-behaviour(ct_suite).
-include_lib("stdlib/include/assert.hrl").
-include_lib("proctor/include/wait.hrl").

-export([
    all/0,
    init_per_suite/1,
    end_per_suite/1,
    init_per_testcase/2,
    end_per_testcase/2
]).

-export([
    %% Dependency cycle detection
    test_dependency_missing_ids_rejected/1,
    test_dependency_shared_ancestor_accepted/1,
    test_dependency_on_a_finished_job_is_not_waited_for/1,
    test_dependency_valid_chain_accepted/1,
    test_dependency_self_reference_safe/1,
    test_dependency_multiple_parents/1,
    %% Bulk retry
    test_retry_by_worker/1,
    test_retry_by_queue/1,
    test_retry_by_tags/1,
    test_retry_by_empty_filter/1,
    test_retry_by_only_retries_terminal/1,
    test_retry_by_state/1,
    %% Dynamic queues
    test_add_queue/1,
    test_add_queue_idempotent/1,
    test_remove_queue/1,
    test_paused_queues_reported/1,
    test_queue_stats_reports_paused/1,
    %% Health check
    test_health_ok/1,
    %% Job archival
    test_archive_jobs/1,
    %% Dashboard search
    test_search_by_state/1,
    test_search_by_worker/1,
    test_search_pagination/1,
    test_search_combined_filters/1,
    %% Edge cases
    test_claim_respects_priority/1,
    test_claim_respects_scheduled_at/1,
    test_claim_answers_in_claim_order/1,
    test_claim_answers_earlier_jobs_first/1,
    test_claim_takes_equal_jobs_oldest_first/1,
    test_claim_reads_the_claim_order_index/1,
    test_fair_claim_answers_in_claim_order/1,
    test_fair_claim_takes_equal_jobs_oldest_first/1,
    test_fair_claim_takes_a_round_by_id/1,
    test_fair_claim_answers_a_round_by_id/1,
    test_fair_claim_passes_over_a_held_job/1,
    test_fair_claim_passes_over_two_held_jobs/1,
    test_fair_claim_locks_in_claim_order/1,
    test_fair_claim_gives_each_unkeyed_job_a_round/1,
    test_fair_claim_takes_a_job_under_a_key_share_lock/1,
    test_fair_claim_skips_a_job_rescheduled_under_it/1,
    test_fair_claim_skips_a_job_claimed_under_it/1,
    test_fair_claim_keeps_a_key_apart_from_an_unkeyed_job/1,
    test_fanout_answers_equal_jobs_by_id/1,
    test_snooze_preserves_attempt_count/1,
    test_snooze_does_not_use_up_attempts/1,
    test_claim_never_exceeds_limit/1,
    test_max_attempts_discards/1,
    test_retryable_job_is_claimed_once_due/1,
    test_retryable_job_is_claimed_fairly_once_due/1,
    test_retry_frees_a_unique_key/1,
    test_an_old_claim_cannot_finish_a_reclaimed_job/1,
    test_a_cancelled_job_keeps_its_state/1,
    test_discard_leaves_a_finished_job_alone/1,
    test_concurrent_claim_no_double_execute/1,
    test_cancel_by_no_match/1,
    test_cancel_by_releases_dependents/1,
    test_insert_minimal_params/1,
    test_debounce_resets_scheduled_at/1,
    test_unique_args_ignore_key_order_and_type/1
]).

-define(POOL, shigoto_test_pool).

all() ->
    [
        test_dependency_missing_ids_rejected,
        test_dependency_shared_ancestor_accepted,
        test_dependency_on_a_finished_job_is_not_waited_for,
        test_dependency_valid_chain_accepted,
        test_dependency_self_reference_safe,
        test_dependency_multiple_parents,
        test_retry_by_worker,
        test_retry_by_queue,
        test_retry_by_tags,
        test_retry_by_empty_filter,
        test_retry_by_only_retries_terminal,
        test_retry_by_state,
        test_add_queue,
        test_add_queue_idempotent,
        test_remove_queue,
        test_paused_queues_reported,
        test_queue_stats_reports_paused,
        test_health_ok,
        test_archive_jobs,
        test_search_by_state,
        test_search_by_worker,
        test_search_pagination,
        test_search_combined_filters,
        test_claim_respects_priority,
        test_claim_respects_scheduled_at,
        test_claim_answers_in_claim_order,
        test_claim_answers_earlier_jobs_first,
        test_claim_takes_equal_jobs_oldest_first,
        test_claim_reads_the_claim_order_index,
        test_fair_claim_answers_in_claim_order,
        test_fair_claim_takes_equal_jobs_oldest_first,
        test_fair_claim_takes_a_round_by_id,
        test_fair_claim_answers_a_round_by_id,
        test_fair_claim_passes_over_a_held_job,
        test_fair_claim_passes_over_two_held_jobs,
        test_fair_claim_locks_in_claim_order,
        test_fair_claim_gives_each_unkeyed_job_a_round,
        test_fair_claim_takes_a_job_under_a_key_share_lock,
        test_fair_claim_skips_a_job_rescheduled_under_it,
        test_fair_claim_skips_a_job_claimed_under_it,
        test_fair_claim_keeps_a_key_apart_from_an_unkeyed_job,
        test_fanout_answers_equal_jobs_by_id,
        test_snooze_preserves_attempt_count,
        test_snooze_does_not_use_up_attempts,
        test_claim_never_exceeds_limit,
        test_max_attempts_discards,
        test_retryable_job_is_claimed_once_due,
        test_retryable_job_is_claimed_fairly_once_due,
        test_retry_frees_a_unique_key,
        test_an_old_claim_cannot_finish_a_reclaimed_job,
        test_a_cancelled_job_keeps_its_state,
        test_discard_leaves_a_finished_job_alone,
        test_concurrent_claim_no_double_execute,
        test_cancel_by_no_match,
        test_cancel_by_releases_dependents,
        test_insert_minimal_params,
        test_debounce_resets_scheduled_at,
        test_unique_args_ignore_key_order_and_type
    ].

init_per_suite(Config) ->
    {ok, _} = application:ensure_all_started(minato),
    ok = shigoto_test_repo:start(),
    ok = shigoto_migration:up(?POOL),
    Config.

end_per_suite(_Config) ->
    ok.

init_per_testcase(_TestCase, Config) ->
    Config.

end_per_testcase(_TestCase, _Config) ->
    cleanup(),
    ok.

%%----------------------------------------------------------------------
%% Dependency cycle detection
%%----------------------------------------------------------------------

test_dependency_missing_ids_rejected(_Config) ->
    Result = shigoto_repo:insert_job(
        ?POOL,
        #{worker => shigoto_test_worker, args => #{}, depends_on => [999999998, 999999999]},
        #{}
    ),
    ?assertMatch({error, {missing_dependencies, _}}, Result).

test_dependency_shared_ancestor_accepted(_Config) ->
    Insert = fun(DependsOn) ->
        {ok, #{id := JobId}} = shigoto_repo:insert_job(
            ?POOL, #{worker => shigoto_test_worker, args => #{}, depends_on => DependsOn}, #{}
        ),
        JobId
    end,
    A = Insert([]),
    B = Insert([A]),
    C = Insert([A]),
    %% A diamond: D waits on B and C, which both wait on A.
    D = Insert([B, C]),
    %% A job may wait on a job and on that job's own dependency.
    E = Insert([A, B]),
    F = Insert([A, B, C, D, E]),
    ?assertMatch({ok, #{depends_on := [B, C]}}, shigoto_repo:get_job(?POOL, D)),
    ?assertMatch({ok, #{depends_on := [A, B]}}, shigoto_repo:get_job(?POOL, E)),
    ?assertMatch({ok, #{depends_on := [A, B, C, D, E]}}, shigoto_repo:get_job(?POOL, F)),
    Run = fun() ->
        {ok, Claimed} = shigoto_repo:claim_jobs(?POOL, ~"default", 10),
        [ok = shigoto_repo:complete_job(?POOL, Job) || Job <- Claimed],
        lists:sort([Id || #{id := Id} <- Claimed])
    end,
    ?assertEqual([[A], [B, C], [D, E], [F], []], [Run() || _ <- lists:seq(1, 5)]).

test_dependency_on_a_finished_job_is_not_waited_for(_Config) ->
    {ok, #{id := Done}} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_test_worker, args => #{~"n" => 1}}, #{}
    ),
    {ok, #{id := Gone}} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_test_worker, args => #{~"n" => 2}}, #{}
    ),
    {ok, [First, _]} = shigoto_repo:claim_jobs(?POOL, ~"default", 10),
    ?assertMatch(#{id := Done}, First),
    ok = shigoto_repo:complete_job(?POOL, First, #{~"rows" => 3}),
    ok = shigoto_repo:cancel_job(?POOL, Gone),
    {ok, #{id := Pending}} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_test_worker, args => #{~"n" => 3}}, #{}
    ),
    {ok, Child} = shigoto_repo:insert_job(
        ?POOL,
        #{
            worker => shigoto_test_worker,
            args => #{~"n" => 4},
            depends_on => [Done, Gone, Pending]
        },
        #{}
    ),
    ?assertMatch(#{depends_on := [Pending]}, Child),
    ?assertEqual(
        #{integer_to_binary(Done) => #{~"rows" => 3}, integer_to_binary(Gone) => null},
        json:decode(maps:get(deps_results, Child))
    ),
    {ok, #{id := Free}} = shigoto_repo:insert_job(
        ?POOL,
        #{worker => shigoto_test_worker, args => #{~"n" => 5}, depends_on => [Done]},
        #{}
    ),
    {ok, Claimed} = shigoto_repo:claim_jobs(?POOL, ~"default", 10),
    ?assertEqual([Pending, Free], lists:sort([Id || #{id := Id} <- Claimed])).

test_dependency_valid_chain_accepted(_Config) ->
    {ok, #{} = A} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_test_worker, args => #{}}, #{}
    ),
    AId = maps:get(id, A),
    {ok, #{} = B} = shigoto_repo:insert_job(
        ?POOL,
        #{worker => shigoto_test_worker, args => #{}, depends_on => [AId]},
        #{}
    ),
    BId = maps:get(id, B),
    {ok, #{} = C} = shigoto_repo:insert_job(
        ?POOL,
        #{worker => shigoto_test_worker, args => #{}, depends_on => [BId]},
        #{}
    ),
    ?assertNotEqual(undefined, maps:get(id, C)).

test_dependency_self_reference_safe(_Config) ->
    %% Can't depend on yourself since you don't have an ID yet
    %% This tests with a nonexistent ID
    Result = shigoto_repo:insert_job(
        ?POOL,
        #{worker => shigoto_test_worker, args => #{}, depends_on => [999999997]},
        #{}
    ),
    ?assertMatch({error, {missing_dependencies, _}}, Result).

test_dependency_multiple_parents(_Config) ->
    {ok, #{} = A} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_test_worker, args => #{}}, #{}
    ),
    {ok, #{} = B} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_test_worker, args => #{}}, #{}
    ),
    AId = maps:get(id, A),
    BId = maps:get(id, B),
    %% C depends on both A and B (fan-in)
    {ok, #{} = C} = shigoto_repo:insert_job(
        ?POOL,
        #{worker => shigoto_test_worker, args => #{}, depends_on => [AId, BId]},
        #{}
    ),
    %% C should not be claimable until both complete
    {ok, Claimed} = shigoto_repo:claim_jobs(?POOL, <<"default">>, 10),
    ClaimedIds = [maps:get(id, J) || J <- Claimed],
    ?assert(lists:member(AId, ClaimedIds)),
    ?assert(lists:member(BId, ClaimedIds)),
    ?assertNot(lists:member(maps:get(id, C), ClaimedIds)),
    %% Complete A — C still blocked
    ok = shigoto_repo:complete_job(?POOL, AId),
    {ok, []} = shigoto_repo:claim_jobs(?POOL, <<"default">>, 10),
    %% Complete B — C now claimable
    ok = shigoto_repo:complete_job(?POOL, BId),
    {ok, [Claimed2]} = shigoto_repo:claim_jobs(?POOL, <<"default">>, 10),
    ?assertEqual(maps:get(id, C), maps:get(id, Claimed2)).

%%----------------------------------------------------------------------
%% Bulk retry
%%----------------------------------------------------------------------

test_retry_by_worker(_Config) ->
    {ok, #{} = J1} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_test_worker, args => #{}}, #{}
    ),
    {ok, #{} = J2} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_tagged_worker, args => #{}}, #{}
    ),
    ok = shigoto_repo:discard_job(?POOL, maps:get(id, J1)),
    ok = shigoto_repo:discard_job(?POOL, maps:get(id, J2)),
    {ok, Count} = shigoto_repo:retry_by(?POOL, #{worker => shigoto_test_worker}),
    ?assertEqual(1, Count),
    %% J1 should be available again
    {ok, J1Updated} = shigoto_repo:get_job(?POOL, maps:get(id, J1)),
    ?assertEqual(<<"available">>, maps:get(state, J1Updated)),
    %% J2 should still be discarded
    {ok, J2Updated} = shigoto_repo:get_job(?POOL, maps:get(id, J2)),
    ?assertEqual(<<"discarded">>, maps:get(state, J2Updated)).

test_retry_by_queue(_Config) ->
    {ok, #{} = J1} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_test_worker, args => #{}, queue => <<"q1">>}, #{}
    ),
    {ok, #{} = J2} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_test_worker, args => #{}, queue => <<"q2">>}, #{}
    ),
    ok = shigoto_repo:cancel_job(?POOL, maps:get(id, J1)),
    ok = shigoto_repo:cancel_job(?POOL, maps:get(id, J2)),
    {ok, 1} = shigoto_repo:retry_by(?POOL, #{queue => <<"q1">>}),
    {ok, J1U} = shigoto_repo:get_job(?POOL, maps:get(id, J1)),
    ?assertEqual(<<"available">>, maps:get(state, J1U)).

test_retry_by_tags(_Config) ->
    {ok, #{} = J1} = shigoto_repo:insert_job(
        ?POOL,
        #{worker => shigoto_test_worker, args => #{}, tags => [<<"urgent">>]},
        #{}
    ),
    {ok, #{} = J2} = shigoto_repo:insert_job(
        ?POOL,
        #{worker => shigoto_test_worker, args => #{}, tags => [<<"low">>]},
        #{}
    ),
    ok = shigoto_repo:discard_job(?POOL, maps:get(id, J1)),
    ok = shigoto_repo:discard_job(?POOL, maps:get(id, J2)),
    {ok, 1} = shigoto_repo:retry_by(?POOL, #{tags => [<<"urgent">>]}),
    {ok, J1U} = shigoto_repo:get_job(?POOL, maps:get(id, J1)),
    ?assertEqual(<<"available">>, maps:get(state, J1U)),
    {ok, J2U} = shigoto_repo:get_job(?POOL, maps:get(id, J2)),
    ?assertEqual(<<"discarded">>, maps:get(state, J2U)).

test_retry_by_empty_filter(_Config) ->
    {ok, #{} = J1} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_test_worker, args => #{}}, #{}
    ),
    {ok, #{} = J2} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_test_worker, args => #{}}, #{}
    ),
    ok = shigoto_repo:discard_job(?POOL, maps:get(id, J1)),
    ok = shigoto_repo:cancel_job(?POOL, maps:get(id, J2)),
    %% Empty filter retries all terminal jobs
    {ok, Count} = shigoto_repo:retry_by(?POOL, #{}),
    ?assertEqual(2, Count).

test_retry_by_only_retries_terminal(_Config) ->
    {ok, _} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_test_worker, args => #{}}, #{}
    ),
    %% Job is available, not terminal — retry_by should not touch it
    {ok, 0} = shigoto_repo:retry_by(?POOL, #{worker => shigoto_test_worker}).

test_retry_by_state(_Config) ->
    {ok, #{id := A}} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_test_worker, args => #{}}, #{}
    ),
    {ok, #{id := B}} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_test_worker, args => #{}}, #{}
    ),
    ok = shigoto_repo:discard_job(?POOL, A),
    ok = shigoto_repo:cancel_job(?POOL, B),
    ?assertEqual({ok, 1}, shigoto:retry_by(?POOL, #{state => ~"discarded"})),
    ?assertMatch({ok, #{state := ~"available"}}, shigoto_repo:get_job(?POOL, A)),
    ?assertMatch({ok, #{state := ~"cancelled"}}, shigoto_repo:get_job(?POOL, B)),
    ?assertEqual({ok, 1}, shigoto:retry_by(?POOL, #{state => [cancelled]})).

%%----------------------------------------------------------------------
%% Dynamic queues
%%----------------------------------------------------------------------

test_add_queue(_Config) ->
    {ok, SupPid} = shigoto_queue_sup:start_link([]),
    try
        {ok, Pid} = shigoto:add_queue(<<"dynamic_test">>, 5),
        ?assert(is_pid(Pid)),
        ok = shigoto:remove_queue(<<"dynamic_test">>)
    after
        unlink(SupPid),
        exit(SupPid, shutdown)
    end.

test_paused_queues_reported(_Config) ->
    ?assertEqual([], shigoto:paused_queues()),
    {ok, SupPid} = shigoto_queue_sup:start_link([]),
    try
        {ok, _} = shigoto:add_queue(~"pause_probe", 1),
        ?assertEqual([], shigoto:paused_queues()),
        ok = shigoto:pause_queue(~"pause_probe"),
        ?assertEqual([~"pause_probe"], shigoto:paused_queues()),
        ok = shigoto:resume_queue(~"pause_probe"),
        ?assertEqual([], shigoto:paused_queues()),
        ok = shigoto:remove_queue(~"pause_probe")
    after
        unlink(SupPid),
        exit(SupPid, shutdown)
    end.

test_queue_stats_reports_paused(_Config) ->
    {ok, _} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_test_worker, args => #{}, queue => ~"stats_paused"}, #{}
    ),
    {ok, SupPid} = shigoto_queue_sup:start_link([]),
    try
        {ok, _} = shigoto:add_queue(~"stats_paused", 1),
        {ok, Active} = shigoto_dashboard:queue_stats(),
        ?assertEqual(false, is_paused_of(~"stats_paused", Active)),
        ok = shigoto:pause_queue(~"stats_paused"),
        {ok, Paused} = shigoto_dashboard:queue_stats(),
        ?assertEqual(true, is_paused_of(~"stats_paused", Paused)),
        ok = shigoto:remove_queue(~"stats_paused")
    after
        unlink(SupPid),
        exit(SupPid, shutdown)
    end.

test_add_queue_idempotent(_Config) ->
    {ok, SupPid} = shigoto_queue_sup:start_link([]),
    try
        {ok, Pid1} = shigoto:add_queue(<<"dynamic_idem">>, 5),
        {ok, Pid2} = shigoto:add_queue(<<"dynamic_idem">>, 5),
        ?assertEqual(Pid1, Pid2),
        ok = shigoto:remove_queue(<<"dynamic_idem">>)
    after
        unlink(SupPid),
        exit(SupPid, shutdown)
    end.

test_remove_queue(_Config) ->
    {ok, SupPid} = shigoto_queue_sup:start_link([]),
    try
        {ok, _} = shigoto:add_queue(<<"dynamic_rm">>, 3),
        ok = shigoto:remove_queue(<<"dynamic_rm">>),
        ?assertMatch({error, _}, shigoto:remove_queue(<<"dynamic_rm">>))
    after
        unlink(SupPid),
        exit(SupPid, shutdown)
    end.

%%----------------------------------------------------------------------
%% Health check
%%----------------------------------------------------------------------

test_health_ok(_Config) ->
    %% Start queue sup with a test queue for health check
    {ok, SupPid} = shigoto_queue_sup:start_link([{<<"health_q">>, 1}]),
    try
        application:set_env(shigoto, queues, [{<<"health_q">>, 1}]),
        {ok, Health} = shigoto:health(),
        ?assertEqual(ok, maps:get(status, Health)),
        ?assert(is_map(maps:get(counts, Health))),
        ?assertEqual(0, maps:get(stale_jobs, Health)),
        ?assert(is_map(maps:get(queues, Health)))
    after
        application:set_env(shigoto, queues, [{<<"default">>, 10}]),
        unlink(SupPid),
        exit(SupPid, shutdown)
    end.

%%----------------------------------------------------------------------
%% Job archival
%%----------------------------------------------------------------------

test_archive_jobs(_Config) ->
    {ok, #{} = Job} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_test_worker, args => #{}}, #{}
    ),
    JobId = maps:get(id, Job),
    {ok, [Claimed]} = shigoto_repo:claim_jobs(?POOL, ~"default", 1),
    ok = shigoto_repo:complete_job(?POOL, Claimed),
    %% Archive with 0 days threshold
    {ok, Count} = shigoto_repo:archive_jobs(?POOL, 0),
    ?assert(Count >= 1),
    %% Job should be gone from main table
    ?assertEqual({error, not_found}, shigoto_repo:get_job(?POOL, JobId)),
    %% But should be in archive
    ArchiveSQL = <<"SELECT id FROM shigoto_jobs_archive WHERE id = $1">>,
    #{rows := ArchiveRows} = shigoto_db:query(?POOL, ArchiveSQL, [JobId]),
    ?assertEqual(1, length(ArchiveRows)).

%%----------------------------------------------------------------------
%% Dashboard search
%%----------------------------------------------------------------------

test_search_by_state(_Config) ->
    {ok, #{} = J1} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_test_worker, args => #{}}, #{}
    ),
    {ok, _J2} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_test_worker, args => #{}}, #{}
    ),
    ok = shigoto_repo:discard_job(?POOL, maps:get(id, J1)),
    {ok, Results} = shigoto_dashboard:search_jobs(#{state => <<"discarded">>}),
    ?assert(length(Results) >= 1),
    lists:foreach(
        fun(#{} = R) -> ?assertEqual(<<"discarded">>, maps:get(state, R)) end,
        Results
    ).

test_search_by_worker(_Config) ->
    {ok, _} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_test_worker, args => #{}}, #{}
    ),
    {ok, _} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_tagged_worker, args => #{}}, #{}
    ),
    {ok, Results} = shigoto_dashboard:search_jobs(#{worker => <<"shigoto_tagged_worker">>}),
    ?assertEqual(1, length(Results)),
    ?assertMatch([#{worker := <<"shigoto_tagged_worker">>} | _], Results).

test_search_pagination(_Config) ->
    lists:foreach(
        fun(I) ->
            shigoto_repo:insert_job(
                ?POOL,
                #{worker => shigoto_test_worker, args => #{<<"i">> => I}},
                #{}
            )
        end,
        lists:seq(1, 10)
    ),
    {ok, Page1} = shigoto_dashboard:search_jobs(#{limit => 3, offset => 0}),
    ?assertEqual(3, length(Page1)),
    {ok, Page2} = shigoto_dashboard:search_jobs(#{limit => 3, offset => 3}),
    ?assertEqual(3, length(Page2)),
    %% Pages should have different jobs (no overlap)
    Page1Ids = [maps:get(id, J) || J <- Page1],
    Page2Ids = [maps:get(id, J) || J <- Page2],
    Overlap = [Id || Id <- Page1Ids, lists:member(Id, Page2Ids)],
    ?assertEqual([], Overlap).

test_search_combined_filters(_Config) ->
    {ok, _} = shigoto_repo:insert_job(
        ?POOL,
        #{worker => shigoto_test_worker, args => #{}, queue => <<"search_q">>},
        #{}
    ),
    {ok, #{} = J2} = shigoto_repo:insert_job(
        ?POOL,
        #{worker => shigoto_tagged_worker, args => #{}, queue => <<"search_q">>},
        #{}
    ),
    ok = shigoto_repo:discard_job(?POOL, maps:get(id, J2)),
    {ok, Results} = shigoto_dashboard:search_jobs(#{
        queue => <<"search_q">>,
        state => <<"discarded">>
    }),
    ?assertEqual(1, length(Results)),
    ?assertMatch([#{worker := <<"shigoto_tagged_worker">>} | _], Results).

%%----------------------------------------------------------------------
%% Edge cases
%%----------------------------------------------------------------------

test_claim_respects_priority(_Config) ->
    {ok, #{} = Low} = shigoto_repo:insert_job(
        ?POOL,
        #{worker => shigoto_test_worker, args => #{<<"p">> => <<"low">>}, priority => 0},
        #{}
    ),
    {ok, #{} = High} = shigoto_repo:insert_job(
        ?POOL,
        #{worker => shigoto_test_worker, args => #{<<"p">> => <<"high">>}, priority => 10},
        #{}
    ),
    %% Claim 1 — should get high priority first
    {ok, [Claimed]} = shigoto_repo:claim_jobs(?POOL, <<"default">>, 1),
    ?assertEqual(maps:get(id, High), maps:get(id, Claimed)),
    %% Claim next — should get low priority
    {ok, [Claimed2]} = shigoto_repo:claim_jobs(?POOL, <<"default">>, 1),
    ?assertEqual(maps:get(id, Low), maps:get(id, Claimed2)).

test_claim_respects_scheduled_at(_Config) ->
    %% Insert a job scheduled in the future
    Future = {{2099, 1, 1}, {0, 0, 0}},
    {ok, _} = shigoto_repo:insert_job(
        ?POOL,
        #{worker => shigoto_test_worker, args => #{}, scheduled_at => Future},
        #{}
    ),
    %% Should not be claimable
    {ok, []} = shigoto_repo:claim_jobs(?POOL, <<"default">>, 10).

test_claim_answers_in_claim_order(_Config) ->
    Ids = [queued(#{priority => Priority}) || Priority <- [0, 5, 10]],
    {ok, Claimed} = shigoto_repo:claim_jobs(?POOL, ~"default", 10),
    ?assertEqual(lists:reverse(Ids), [Id || #{id := Id} <- Claimed]).

test_claim_answers_earlier_jobs_first(_Config) ->
    Later = queued(#{}),
    Earlier = queued(#{scheduled_at => {{2020, 1, 1}, {0, 0, 0}}}),
    {ok, Claimed} = shigoto_repo:claim_jobs(?POOL, ~"default", 10),
    ?assertEqual([Earlier, Later], [Id || #{id := Id} <- Claimed]).

test_claim_takes_equal_jobs_oldest_first(_Config) ->
    Ids = [queued(#{}) || _ <- lists:seq(1, 3)],
    ok = rewritten(lists:reverse(Ids)),
    {ok, Together} = shigoto_repo:claim_jobs(?POOL, ~"default", 2),
    {ok, Last} = shigoto_repo:claim_jobs(?POOL, ~"default", 2),
    ?assertEqual(Ids, [Id || #{id := Id} <- Together ++ Last]).

%% The index is built from PostgreSQL 18 on, and by hand before that, so the
%% statement has to fit it on every server: built here where the migration
%% left it out. PostgreSQL scans and sorts the few rows of a test, so it is
%% told not to where an index can do the work. What is left to check is that
%% one can: the locking select reads the claim order index and hands its rows
%% to the lock as they come, with no sort in between.
test_claim_reads_the_claim_order_index(_Config) ->
    #{rows := [#{built := Built}]} = shigoto_db:query(
        ?POOL, ~"SELECT to_regclass('shigoto_jobs_claim_order_idx') IS NOT NULL AS built", []
    ),
    #{} = shigoto_db:query(
        ?POOL,
        ~"""
        CREATE INDEX IF NOT EXISTS shigoto_jobs_claim_order_idx
        ON shigoto_jobs (queue, priority DESC, scheduled_at, id)
        WHERE state IN ('available', 'retryable') AND depends_on = '{}'
        """,
        []
    ),
    try
        _ = [queued(#{priority => Priority}) || Priority <- [0, 5, 10]],
        ?assertNotEqual(
            nomatch,
            binary:match(
                read_under_the_lock(claim_plan()),
                ~"Index Scan using shigoto_jobs_claim_order_idx"
            )
        )
    after
        case Built of
            true -> ok;
            false -> #{} = shigoto_db:query(?POOL, ~"DROP INDEX shigoto_jobs_claim_order_idx", [])
        end
    end.

claim_plan() ->
    shigoto_db:transaction(?POOL, fun() ->
        _ = [
            #{} = shigoto_db:query(?POOL, Setting, [])
         || Setting <- [
                ~"SET LOCAL enable_seqscan = off",
                ~"SET LOCAL enable_bitmapscan = off",
                ~"SET LOCAL enable_sort = off"
            ]
        ],
        #{rows := Rows} = shigoto_db:query(
            ?POOL, [~"EXPLAIN (COSTS OFF) ", shigoto_repo:claim_statement()], [~"default", 10]
        ),
        [Line || #{} = Row <- Rows, Line <- maps:values(Row), is_binary(Line)]
    end).

read_under_the_lock([Line, Read | Rest]) ->
    case binary:match(Line, ~"LockRows") of
        nomatch -> read_under_the_lock([Read | Rest]);
        _Found -> Read
    end.

test_fair_claim_answers_in_claim_order(_Config) ->
    First = queued(#{partition_key => ~"a"}),
    Second = queued(#{partition_key => ~"a"}),
    Other = queued(#{partition_key => ~"b"}),
    {ok, Claimed} = shigoto_repo:claim_jobs_fair(?POOL, ~"default", 10),
    ?assertEqual([First, Other, Second], [Id || #{id := Id} <- Claimed]).

test_fair_claim_takes_equal_jobs_oldest_first(_Config) ->
    Ids = [queued(#{partition_key => ~"a"}) || _ <- lists:seq(1, 3)],
    ok = rewritten(lists:reverse(Ids)),
    {ok, [#{id := First}]} = shigoto_repo:claim_jobs_fair(?POOL, ~"default", 1),
    {ok, [#{id := Second}]} = shigoto_repo:claim_jobs_fair(?POOL, ~"default", 1),
    {ok, [#{id := Third}]} = shigoto_repo:claim_jobs_fair(?POOL, ~"default", 1),
    ?assertEqual(Ids, [First, Second, Third]).

test_fair_claim_takes_a_round_by_id(_Config) ->
    Low = queued(#{partition_key => ~"c", priority => 0}),
    Early = queued(#{partition_key => ~"b", priority => 10}),
    Loose = queued(#{priority => 5}),
    Late = queued(#{partition_key => ~"b", priority => 10}),
    {ok, [#{id := First}]} = shigoto_repo:claim_jobs_fair(?POOL, ~"default", 1),
    {ok, Rest} = shigoto_repo:claim_jobs_fair(?POOL, ~"default", 10),
    ?assertEqual([Low, Early, Loose, Late], [First | [Id || #{id := Id} <- Rest]]).

test_fair_claim_answers_a_round_by_id(_Config) ->
    Ids = [queued(#{partition_key => Key}) || Key <- [~"a", ~"b", ~"c"]],
    ok = rewritten(lists:reverse(Ids)),
    {ok, Claimed} = shigoto_repo:claim_jobs_fair(?POOL, ~"default", 10),
    ?assertEqual(Ids, [Id || #{id := Id} <- Claimed]).

test_fair_claim_passes_over_a_held_job(_Config) ->
    [Held | Free] = [queued(#{partition_key => Key}) || Key <- [~"a", ~"b", ~"c", ~"d"]],
    Holder = held(Held, ~"FOR UPDATE"),
    try
        {ok, Claimed} = shigoto_repo:claim_jobs_fair(?POOL, ~"default", 2),
        ?assertEqual(lists:sublist(Free, 2), ids(Claimed))
    after
        released(Holder)
    end,
    {ok, Rest} = shigoto_repo:claim_jobs_fair(?POOL, ~"default", 1 bsl 31 - 1),
    ?assertEqual([Held, lists:last(Free)], ids(Rest)).

test_fair_claim_passes_over_two_held_jobs(_Config) ->
    [First, Second | Free] = [
        queued(#{partition_key => Key})
     || Key <- [~"a", ~"b", ~"c", ~"d", ~"e"]
    ],
    Holders = [held(Id, ~"FOR UPDATE") || Id <- [First, Second]],
    try
        {ok, Claimed} = shigoto_repo:claim_jobs_fair(?POOL, ~"default", 2),
        ?assertEqual(lists:sublist(Free, 2), ids(Claimed))
    after
        [released(Holder) || Holder <- Holders]
    end.

test_fair_claim_locks_in_claim_order(_Config) ->
    [First | _] = [queued(#{partition_key => ~"a"}) || _ <- lists:seq(1, 5)],
    Other = queued(#{partition_key => ~"b"}),
    {ok, Claimed} = shigoto_repo:claim_jobs_fair(?POOL, ~"default", 2),
    ?assertEqual([First, Other], ids(Claimed)).

test_fair_claim_gives_each_unkeyed_job_a_round(_Config) ->
    First = queued(#{}),
    Second = queued(#{}),
    _Keyed = [queued(#{partition_key => ~"a"}) || _ <- lists:seq(1, 2)],
    {ok, Claimed} = shigoto_repo:claim_jobs_fair(?POOL, ~"default", 2),
    ?assertEqual([First, Second], ids(Claimed)).

%% A row of another table that references the job takes this lock.
test_fair_claim_takes_a_job_under_a_key_share_lock(_Config) ->
    Job = queued(#{partition_key => ~"a"}),
    Holder = held(Job, ~"FOR KEY SHARE"),
    try
        {ok, Claimed} = shigoto_repo:claim_jobs_fair(?POOL, ~"default", 1),
        ?assertEqual([Job], ids(Claimed))
    after
        released(Holder)
    end.

test_fair_claim_skips_a_job_rescheduled_under_it(_Config) ->
    Job = queued(#{partition_key => ~"a"}),
    ?assertEqual(
        [],
        changed_under_claim(
            ~"UPDATE shigoto_jobs SET scheduled_at = now() + interval '1 hour' WHERE id = $1", Job
        )
    ).

test_fair_claim_skips_a_job_claimed_under_it(_Config) ->
    Job = queued(#{partition_key => ~"a"}),
    ?assertEqual(
        [],
        changed_under_claim(
            ~"UPDATE shigoto_jobs SET state = 'executing', attempt = attempt + 1 WHERE id = $1", Job
        )
    ),
    ?assertMatch({ok, #{attempt := 1}}, shigoto_repo:get_job(?POOL, Job)).

%% A job without a key is a partition of its own, also beside a key that
%% spells out its id.
test_fair_claim_keeps_a_key_apart_from_an_unkeyed_job(_Config) ->
    Loose = queued(#{}),
    Named = queued(#{partition_key => <<"null_", (integer_to_binary(Loose))/binary>>}),
    _Later = queued(#{partition_key => ~"other"}),
    {ok, Claimed} = shigoto_repo:claim_jobs_fair(?POOL, ~"default", 2),
    ?assertEqual([Loose, Named], [Id || #{id := Id} <- Claimed]).

test_fanout_answers_equal_jobs_by_id(_Config) ->
    Job = #{worker => shigoto_test_worker, args => #{}},
    {ok, Inserted} = shigoto_repo:insert_all(?POOL, [Job, Job, Job], #{}),
    Ids = [Id || #{id := Id} <- Inserted],
    ok = rewritten(lists:reverse(Ids)),
    {ok, Fetched} = shigoto_repo:fetch_fanout_jobs(?POOL, ~"default", 60),
    ?assertEqual(Ids, [Id || #{id := Id} <- Fetched]).

test_snooze_preserves_attempt_count(_Config) ->
    {ok, #{} = Job} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_snooze_worker, args => #{}}, #{}
    ),
    JobId = maps:get(id, Job),
    {ok, [Claimed]} = shigoto_repo:claim_jobs(?POOL, <<"default">>, 1),
    %% Attempt is now 1 after claim
    ?assertEqual(1, maps:get(attempt, Claimed)),
    {snooze, 60} = shigoto_executor:execute_sync(Claimed, ?POOL, 5000),
    %% Snoozed job should keep attempt=1 (snooze doesn't count as failure)
    {ok, Snoozed} = shigoto_repo:get_job(?POOL, JobId),
    ?assertEqual(1, maps:get(attempt, Snoozed)),
    ?assertEqual(<<"available">>, maps:get(state, Snoozed)).

test_snooze_does_not_use_up_attempts(_Config) ->
    {ok, #{id := JobId}} = shigoto_repo:insert_job(
        ?POOL,
        #{worker => shigoto_test_worker, args => #{~"action" => ~"fail"}, max_attempts => 2},
        #{}
    ),
    {ok, [_First]} = shigoto_repo:claim_jobs(?POOL, ~"default", 1),
    ok = shigoto_repo:snooze_job(?POOL, JobId, 60),
    make_due(JobId),
    {ok, [Second]} = shigoto_repo:claim_jobs(?POOL, ~"default", 1),
    {error, _} = shigoto_executor:execute_sync(Second, ?POOL, 5000),
    ?assertMatch(
        {ok, #{state := ~"retryable", attempt := 2}}, shigoto_repo:get_job(?POOL, JobId)
    ).

test_claim_never_exceeds_limit(_Config) ->
    Queue = ~"claim_limit",
    Insert = fun() ->
        {ok, _} = shigoto_repo:insert_job(
            ?POOL, #{worker => shigoto_test_worker, args => #{}, queue => Queue}, #{}
        )
    end,
    Insert(),
    #{} = shigoto_db:query(?POOL, ~"ANALYZE shigoto_jobs", []),
    Insert(),
    Insert(),
    %% Stale statistics and no Materialize make PostgreSQL plan a nested loop
    %% semi join that rescans the claim's subquery once per outer row.
    {ok, Claimed} = shigoto_db:transaction(?POOL, fun() ->
        #{} = shigoto_db:query(?POOL, ~"SET LOCAL enable_material = off", []),
        shigoto_repo:claim_jobs(?POOL, Queue, 1)
    end),
    ?assertEqual(1, length(Claimed)).

test_max_attempts_discards(_Config) ->
    {ok, #{} = Job} = shigoto_repo:insert_job(
        ?POOL,
        #{worker => shigoto_test_worker, args => #{<<"action">> => <<"fail">>}, max_attempts => 1},
        #{}
    ),
    JobId = maps:get(id, Job),
    {ok, [Claimed]} = shigoto_repo:claim_jobs(?POOL, <<"default">>, 1),
    {error, _} = shigoto_executor:execute_sync(Claimed, ?POOL, 5000),
    {ok, Failed} = shigoto_repo:get_job(?POOL, JobId),
    ?assertEqual(<<"discarded">>, maps:get(state, Failed)).

test_retryable_job_is_claimed_once_due(_Config) ->
    JobId = failed_once(#{}),
    ?assertMatch({ok, #{state := ~"retryable", attempt := 1}}, shigoto_repo:get_job(?POOL, JobId)),
    %% The backoff is not over: the job waits.
    ?assertEqual({ok, []}, shigoto_repo:claim_jobs(?POOL, ~"default", 10)),
    make_due(JobId),
    {ok, [Retried]} = shigoto_repo:claim_jobs(?POOL, ~"default", 10),
    ?assertMatch(#{id := JobId, state := ~"executing", attempt := 2}, Retried).

test_retryable_job_is_claimed_fairly_once_due(_Config) ->
    JobId = failed_once(#{partition_key => ~"tenant"}),
    ?assertEqual({ok, []}, shigoto_repo:claim_jobs_fair(?POOL, ~"default", 10)),
    make_due(JobId),
    {ok, [Retried]} = shigoto_repo:claim_jobs_fair(?POOL, ~"default", 10),
    ?assertMatch(#{id := JobId, state := ~"executing", attempt := 2}, Retried).

test_retry_frees_a_unique_key(_Config) ->
    Unique = #{unique => #{keys => [worker, args]}},
    Params = #{worker => shigoto_test_worker, args => #{~"action" => ~"fail"}},
    {ok, #{id := JobId}} = shigoto_repo:insert_job(?POOL, Params, Unique),
    {ok, [First]} = shigoto_repo:claim_jobs(?POOL, ~"default", 1),
    ok = shigoto_repo:fail_job(?POOL, First, boom, 60),
    ?assertMatch({ok, {conflict, #{id := JobId}}}, shigoto_repo:insert_job(?POOL, Params, Unique)),
    make_due(JobId),
    {ok, [Second]} = shigoto_repo:claim_jobs(?POOL, ~"default", 1),
    ok = shigoto_repo:complete_job(?POOL, maps:get(id, Second)),
    {ok, #{id := NextId}} = shigoto_repo:insert_job(?POOL, Params, Unique),
    ?assertNotEqual(JobId, NextId).

test_an_old_claim_cannot_finish_a_reclaimed_job(_Config) ->
    {ok, #{id := JobId}} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_test_worker, args => #{}}, #{}
    ),
    {ok, [First]} = shigoto_repo:claim_jobs(?POOL, ~"default", 1),
    %% What the stale-job rescue does: the row goes back and is claimed again.
    #{} = shigoto_db:query(
        ?POOL, ~"UPDATE shigoto_jobs SET state = 'available' WHERE id = $1", [JobId]
    ),
    {ok, [Second]} = shigoto_repo:claim_jobs(?POOL, ~"default", 1),
    ?assertMatch(#{id := JobId, attempt := 2}, Second),
    ?assertEqual({error, lost}, shigoto_repo:complete_job(?POOL, First, ~"stale")),
    ?assertEqual({error, lost}, shigoto_repo:fail_job(?POOL, First, boom, 60)),
    ?assertEqual({error, lost}, shigoto_repo:snooze_job(?POOL, First, 60)),
    ?assertMatch(
        {ok, #{state := ~"executing", attempt := 2, max_attempts := 3, errors := ~"[]"}},
        shigoto_repo:get_job(?POOL, JobId)
    ),
    ok = shigoto_repo:complete_job(?POOL, Second, ~"current"),
    {ok, #{state := ~"completed", result := Result}} = shigoto_repo:get_job(?POOL, JobId),
    ?assertEqual(~"current", json:decode(Result)).

test_a_cancelled_job_keeps_its_state(_Config) ->
    {ok, #{id := JobId}} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_test_worker, args => #{}}, #{}
    ),
    {ok, [Claimed]} = shigoto_repo:claim_jobs(?POOL, ~"default", 1),
    ok = shigoto_repo:cancel_job(?POOL, JobId),
    ?assertEqual({error, lost}, shigoto_repo:complete_job(?POOL, Claimed)),
    ?assertEqual({error, lost}, shigoto_repo:complete_job(?POOL, JobId)),
    ?assertEqual({error, lost}, shigoto_repo:fail_job(?POOL, Claimed, boom, 60)),
    ?assertEqual({error, lost}, shigoto_repo:snooze_job(?POOL, Claimed, 60)),
    ?assertMatch(
        {ok, #{state := ~"cancelled", completed_at := null, errors := ~"[]"}},
        shigoto_repo:get_job(?POOL, JobId)
    ).

test_discard_leaves_a_finished_job_alone(_Config) ->
    {ok, #{id := JobId}} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_test_worker, args => #{}}, #{}
    ),
    {ok, [Claimed]} = shigoto_repo:claim_jobs(?POOL, ~"default", 1),
    ok = shigoto_repo:complete_job(?POOL, Claimed),
    ok = shigoto_repo:discard_job(?POOL, JobId),
    ?assertMatch(
        {ok, #{state := ~"completed", discarded_at := null}}, shigoto_repo:get_job(?POOL, JobId)
    ).

test_concurrent_claim_no_double_execute(_Config) ->
    {ok, _} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_test_worker, args => #{}}, #{}
    ),
    Self = self(),
    Claim = fun() ->
        Result = shigoto_repo:claim_jobs(?POOL, <<"default">>, 1),
        Self ! {claimed, self(), Result}
    end,
    Pid1 = spawn(Claim),
    Pid2 = spawn(Claim),
    R1 =
        receive
            {claimed, Pid1, Res1} -> Res1
        after 5000 -> timeout
        end,
    R2 =
        receive
            {claimed, Pid2, Res2} -> Res2
        after 5000 -> timeout
        end,
    %% Exactly one should get the job, the other gets empty list
    Results = [{ok, length(Jobs)} || {ok, Jobs} <- [R1, R2]],
    ?assertEqual(lists:sort([{ok, 0}, {ok, 1}]), lists:sort(Results)).

test_cancel_by_no_match(_Config) ->
    {ok, _} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_test_worker, args => #{}}, #{}
    ),
    %% Cancel by nonexistent worker
    {ok, 0} = shigoto_repo:cancel_by(?POOL, #{worker => nonexistent_worker}).

test_cancel_by_releases_dependents(_Config) ->
    Insert = fun(Params) ->
        {ok, #{id := JobId}} = shigoto_repo:insert_job(
            ?POOL, Params#{worker => shigoto_test_worker}, #{}
        ),
        JobId
    end,
    First = Insert(#{args => #{~"n" => 1}, tags => [~"doomed"]}),
    Second = Insert(#{args => #{~"n" => 2}, tags => [~"doomed"]}),
    Kept = Insert(#{args => #{~"n" => 3}}),
    %% Waits on both cancelled jobs, and on one that is not cancelled.
    Child = Insert(#{args => #{~"n" => 4}, depends_on => [First, Second]}),
    Waiting = Insert(#{args => #{~"n" => 5}, depends_on => [First, Kept]}),
    %% Cancelled in the same statement as the job it waits on.
    Doomed = Insert(#{args => #{~"n" => 6}, depends_on => [First], tags => [~"doomed"]}),
    ?assertEqual({ok, 3}, shigoto_repo:cancel_by(?POOL, #{tags => [~"doomed"]})),
    [
        ?assertMatch({ok, #{state := ~"cancelled"}}, shigoto_repo:get_job(?POOL, Id))
     || Id <- [First, Second, Doomed]
    ],
    ?assertMatch(
        {ok, #{state := ~"available", depends_on := []}}, shigoto_repo:get_job(?POOL, Child)
    ),
    ?assertMatch(
        {ok, #{state := ~"available", depends_on := [Kept]}}, shigoto_repo:get_job(?POOL, Waiting)
    ),
    {ok, Claimed} = shigoto_repo:claim_jobs(?POOL, ~"default", 10),
    ?assertEqual([Kept, Child], lists:sort([Id || #{id := Id} <- Claimed])).

test_insert_minimal_params(_Config) ->
    {ok, #{} = Job} = shigoto_repo:insert_job(
        ?POOL,
        #{worker => shigoto_test_worker, args => #{}},
        #{}
    ),
    ?assertEqual(<<"default">>, maps:get(queue, Job)),
    ?assertEqual(0, maps:get(priority, Job)),
    ?assertEqual(3, maps:get(max_attempts, Job)),
    ?assertEqual(<<"available">>, maps:get(state, Job)),
    ?assertEqual(0, maps:get(attempt, Job)),
    ?assertEqual(0, maps:get(progress, Job)).

test_debounce_resets_scheduled_at(_Config) ->
    Unique = #{keys => [worker, args], debounce => 10},
    Params = #{worker => shigoto_test_worker, args => #{<<"db">> => 1}},
    {ok, #{} = Job1} = shigoto_repo:insert_job(?POOL, Params, #{unique => Unique}),
    ScheduledAt1 = maps:get(scheduled_at, Job1),
    timer:sleep(100),
    {ok, {conflict, Job2}} = shigoto_repo:insert_job(?POOL, Params, #{unique => Unique}),
    ScheduledAt2 = maps:get(scheduled_at, Job2),
    %% Debounce should have reset scheduled_at to a later time
    ?assertNotEqual(ScheduledAt1, ScheduledAt2).

%% The unique key is made from the args with their keys sorted: atom keys
%% would otherwise follow the order the atoms were created on the node, and
%% the same args given with binary keys are the same job.
test_unique_args_ignore_key_order_and_type(_Config) ->
    Unique = #{unique => #{keys => [worker, args]}},
    Suffix = integer_to_list(erlang:unique_integer([positive])),
    [Zeta, Alpha] = [list_to_atom(Name ++ Suffix) || Name <- ["zeta_", "alpha_"]],
    Atoms = #{Zeta => 1, Alpha => 2},
    Binaries = #{atom_to_binary(Alpha) => 2, atom_to_binary(Zeta) => 1},
    {ok, #{id := Id, unique_key := Key}} = shigoto_repo:insert_job(
        ?POOL, #{worker => shigoto_test_worker, args => Atoms}, Unique
    ),
    ?assertEqual(
        <<"{\"alpha_", (list_to_binary(Suffix))/binary, "\":2,\"zeta_",
            (list_to_binary(Suffix))/binary, "\":1}:shigoto_test_worker">>,
        Key
    ),
    ?assertMatch(
        {ok, {conflict, #{id := Id}}},
        shigoto_repo:insert_job(?POOL, #{worker => shigoto_test_worker, args => Binaries}, Unique)
    ).

%%----------------------------------------------------------------------
%% Helpers
%%----------------------------------------------------------------------

%% Runs a fair claim that stops in a shadowed now() after it has read the
%% table, changes the job meanwhile, and answers the ids the claim took: only
%% the check under the lock can see the change.
changed_under_claim(Change, Job) ->
    #{} = shigoto_db:query(?POOL, ~"DROP SCHEMA IF EXISTS shigoto_probe CASCADE", []),
    #{} = shigoto_db:query(?POOL, ~"CREATE SCHEMA shigoto_probe", []),
    #{} = shigoto_db:query(
        ?POOL,
        ~"""
        CREATE FUNCTION shigoto_probe.now() RETURNS timestamptz VOLATILE LANGUAGE plpgsql AS $$
        BEGIN
          PERFORM pg_advisory_lock_shared(4711);
          PERFORM pg_advisory_unlock_shared(4711);
          RETURN pg_catalog.now();
        END $$
        """,
        []
    ),
    Self = self(),
    Gate = spawn_link(fun() ->
        shigoto_db:transaction(?POOL, fun() ->
            #{} = shigoto_db:query(?POOL, ~"SELECT pg_advisory_xact_lock(4711)", []),
            Self ! shut,
            receive
                open -> ok
            end
        end)
    end),
    receive
        shut -> ok
    after 5000 -> ct:fail(gate_did_not_shut)
    end,
    try
        spawn_link(fun() ->
            Result = shigoto_db:transaction(?POOL, fun() ->
                #{} = shigoto_db:query(
                    ?POOL, ~"SET LOCAL search_path = shigoto_probe, pg_catalog, public", []
                ),
                shigoto_repo:claim_jobs_fair(?POOL, ~"default", 1)
            end),
            Self ! {claimed, Result}
        end),
        ok = stopped(),
        #{} = shigoto_db:query(?POOL, Change, [Job]),
        Gate ! open,
        receive
            {claimed, {ok, Claimed}} -> ids(Claimed)
        after 10000 -> ct:fail(claim_did_not_end)
        end
    after
        Gate ! open,
        shigoto_db:query(?POOL, ~"DROP SCHEMA shigoto_probe CASCADE", [])
    end.

%% The claim waits on the advisory lock the gate holds.
stopped() ->
    #{} = ?wait_match(
        #{rows := [#{n := 1}]},
        shigoto_db:query(
            ?POOL,
            ~"SELECT count(*) AS n FROM pg_locks WHERE locktype = 'advisory' AND NOT granted",
            []
        ),
        5000
    ),
    ok.

held(Id, Mode) ->
    Self = self(),
    Holder = spawn_link(fun() ->
        shigoto_db:transaction(?POOL, fun() ->
            #{rows := [_]} = shigoto_db:query(
                ?POOL, [~"SELECT id FROM shigoto_jobs WHERE id = $1 ", Mode], [Id]
            ),
            Self ! {holding, self()},
            receive
                release -> ok
            end
        end),
        Self ! {released, self()}
    end),
    receive
        {holding, Holder} -> Holder
    after 5000 -> ct:fail(holder_did_not_lock)
    end.

released(Holder) ->
    Holder ! release,
    receive
        {released, Holder} -> ok
    after 5000 -> ct:fail(holder_did_not_release)
    end.

ids(Jobs) ->
    [Id || #{id := Id} <- Jobs].

queued(Extra) ->
    {ok, #{id := JobId}} = shigoto_repo:insert_job(
        ?POOL, Extra#{worker => shigoto_test_worker, args => #{}}, #{}
    ),
    JobId.

%% With one `scheduled_at` only `id` orders the jobs. Their rows are written
%% again in the order given, which is then the order a scan finds them in and
%% the one a statement that ignored `id` would answer.
rewritten(Ids) ->
    _ = [
        #{} = shigoto_db:query(
            ?POOL,
            ~"UPDATE shigoto_jobs SET scheduled_at = '2020-01-01T00:00:00Z' WHERE id = $1",
            [Id]
        )
     || Id <- Ids
    ],
    ok.

failed_once(Extra) ->
    {ok, #{id := JobId}} = shigoto_repo:insert_job(
        ?POOL, Extra#{worker => shigoto_test_worker, args => #{~"action" => ~"fail"}}, #{}
    ),
    {ok, [Claimed]} = shigoto_repo:claim_jobs(?POOL, ~"default", 1),
    ok = shigoto_repo:fail_job(?POOL, Claimed, boom, 3600),
    JobId.

make_due(JobId) ->
    #{} = shigoto_db:query(
        ?POOL, ~"UPDATE shigoto_jobs SET scheduled_at = now() WHERE id = $1", [JobId]
    ),
    ok.

is_paused_of(Queue, Stats) ->
    [Row] = [S || #{queue := Q} = S <- Stats, Q =:= Queue],
    maps:get(is_paused, Row).

cleanup() ->
    shigoto_db:query(?POOL, <<"DELETE FROM shigoto_jobs">>, []),
    shigoto_db:query(?POOL, <<"DELETE FROM shigoto_jobs_archive">>, []),
    shigoto_db:query(?POOL, <<"DELETE FROM shigoto_batches">>, []),
    ok.
