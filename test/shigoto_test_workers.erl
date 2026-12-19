-module(shigoto_test_workers).
-moduledoc "The worker modules of the test suites, as `test/sys.config` sets them.".

-export([all/0, restore/0]).

all() ->
    [
        shigoto_backoff_worker,
        shigoto_batch_callback_worker,
        shigoto_callback_probe_worker,
        shigoto_canary_other_worker,
        shigoto_canary_worker,
        shigoto_cluster_worker,
        shigoto_configured_worker,
        shigoto_discard_worker,
        shigoto_gated_worker,
        shigoto_global_conc2_worker,
        shigoto_global_conc_worker,
        shigoto_lifecycle_worker,
        shigoto_middleware_worker,
        shigoto_overflow_worker,
        shigoto_progress_worker,
        shigoto_result_worker,
        shigoto_sandbox_probe_worker,
        shigoto_snooze_worker,
        shigoto_tagged_worker,
        shigoto_test_worker,
        shigoto_timeout_worker,
        shigoto_unique_queue_worker,
        shigoto_unique_worker,
        shigoto_urgent_worker
    ].

restore() ->
    ok = application:set_env(shigoto, workers, all()).
