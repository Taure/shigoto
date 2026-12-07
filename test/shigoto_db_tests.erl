-module(shigoto_db_tests).

-include_lib("eunit/include/eunit.hrl").

-define(POOL, shigoto_db_tests_pool).

%% minato answers `command` as an atom for the command tags it knows and as
%% the tag itself, a binary, for one it does not. No statement shigoto runs
%% has such a tag today, and no released server can be made to send one, so
%% the connection here is a process that answers what it is told to. It
%% stands where shigoto_db keeps the connection of an open transaction, which
%% is the one place a statement is sent to a process this test can be.
db_test_() ->
    {foreach, fun() -> ok end, fun(_) -> erlang:erase({{shigoto_db, holder}, ?POOL}) end, [
        fun a_command_minato_does_not_know_is_answered_as_it_came/0,
        fun a_statement_that_ran_is_ok_whatever_its_command/0,
        fun a_statement_that_failed_is_still_an_error/0,
        fun a_column_under_its_name_as_a_binary_is_passed_on/0,
        fun the_columns_are_named_once/0
    ]}.

a_command_minato_does_not_know_is_answered_as_it_came() ->
    Result = #{command => ~"MERGE", num_rows => 3, rows => []},
    answering(Result),
    ?assertEqual(Result, shigoto_db:query(?POOL, ~"MERGE INTO t USING s ON true", [])),
    ?assertEqual(
        Result, shigoto_db:transaction(?POOL, fun() -> shigoto_db:query(?POOL, ~"x", []) end)
    ).

a_statement_that_ran_is_ok_whatever_its_command() ->
    [
        begin
            answering(#{command => Command, num_rows => 1, rows => []}),
            ?assertEqual({Command, ok}, {Command, shigoto_repo:update_progress(?POOL, 1, 50)}),
            ?assertEqual({Command, ok}, {Command, shigoto_batch:increment_total(?POOL, 1)}),
            ?assertEqual(
                {Command, ok},
                {Command,
                    shigoto_repo:upsert_cron_entry(?POOL, #{
                        name => ~"nightly", worker => shigoto_test_worker, schedule => ~"@daily"
                    })}
            )
        end
     || Command <- [update, insert, ~"UPDATE", ~"SOMETHING NEW"]
    ].

a_statement_that_failed_is_still_an_error() ->
    Refused = {error, {pgsql_error, #{code => ~"42P01"}}},
    answering(Refused),
    ?assertEqual(Refused, shigoto_repo:update_progress(?POOL, 1, 50)),
    ?assertEqual(Refused, shigoto_batch:increment_total(?POOL, 1)),
    ?assertEqual(Refused, shigoto_db:query(?POOL, ~"SELECT 1", [])).

%% What a client that makes no atoms answers for a column no module names.
a_column_under_its_name_as_a_binary_is_passed_on() ->
    Row = #{
        id => 7,
        worker => ~"shigoto_test_worker",
        queue => ~"default",
        state => ~"discarded",
        args => ~"{}",
        meta => ~"{}",
        errors => ~"[]",
        ~"added_by_the_operator" => ~"kept"
    },
    answering(#{command => select, num_rows => 1, rows => [Row]}),
    ?assertEqual({ok, Row}, shigoto_repo:get_job(?POOL, 7)),
    ?assertMatch(#{~"added_by_the_operator" := ~"kept"}, shigoto_job:redact(Row)),
    {ok, shigoto_test_worker, Opened} = shigoto_job:opened(Row),
    ?assertMatch(#{~"added_by_the_operator" := ~"kept", args := #{}}, Opened),
    ?assertMatch(#{~"worker" := ~"shigoto_test_worker"}, shigoto_error:entry(Row, timeout)).

the_columns_are_named_once() ->
    Columns = shigoto_db:columns(),
    ?assertEqual(lists:usort(Columns), Columns),
    ?assert(lists:all(fun is_atom/1, Columns)).

%% minato checks the options of a connection before it opens a socket, so
%% none of these needs a database. Nothing is started for a connection it
%% would refuse: a pool or a listener started only to stop is a crash report.
options_test_() ->
    [
        fun tls_options_without_tls_start_no_pool/0,
        fun tls_options_without_tls_start_no_listener/0,
        fun an_option_minato_does_not_take_as_written_is_named/0,
        fun a_connection_without_a_user_starts_nothing/0,
        fun a_name_minato_keeps_for_itself_is_no_pool/0,
        fun every_option_of_a_minato_connection_is_handed_on/0,
        fun a_password_minato_cannot_use_is_refused/0,
        fun a_refused_password_starts_nothing_and_is_not_logged/0,
        fun an_option_handed_on_is_one_minato_can_refuse/0,
        fun a_key_nothing_reads_is_refused_by_name/0,
        fun a_key_of_a_pool_or_of_a_kura_repo_is_taken/0,
        fun every_key_kura_postgres_reads_is_taken/0
    ].

tls_options_without_tls_start_no_pool() ->
    [
        begin
            ?assertEqual(
                {{error, {invalid_option, ssl_options}}, []},
                with_errors_logged(fun() -> shigoto_db:start_pool(?POOL, Config) end)
            ),
            ?assertEqual(undefined, whereis(?POOL))
        end
     || Config <- [
            (connection())#{ssl_options => [{verify, verify_peer}]},
            (connection())#{ssl => false, ssl_options => []}
        ]
    ].

tls_options_without_tls_start_no_listener() ->
    Config = (connection())#{ssl_options => [{verify, verify_peer}]},
    ?assertEqual(
        {{error, {invalid_option, ssl_options}}, []},
        with_errors_logged(fun() -> shigoto_db:start_listener(?POOL, Config) end)
    ),
    ?assertEqual(undefined, whereis(?POOL)).

an_option_minato_does_not_take_as_written_is_named() ->
    [
        ?assertEqual(
            {Key, {{error, {invalid_option, Key}}, []}},
            {Key,
                with_errors_logged(fun() ->
                    shigoto_db:start_pool(?POOL, maps:merge(connection(), Config))
                end)}
        )
     || {Key, Config} <- [
            {ssl, #{ssl => ~"true"}},
            {ssl_options, #{ssl => true, ssl_options => [{reuse_sessions, true}]}},
            {host, #{hostname => 5432}},
            {password, #{password => 5432}}
        ]
    ].

a_connection_without_a_user_starts_nothing() ->
    Config = maps:remove(user, connection()),
    ?assertEqual(
        {{error, {missing_option, user}}, []},
        with_errors_logged(fun() -> shigoto_db:start_pool(?POOL, Config) end)
    ),
    ?assertEqual(
        {{error, {missing_option, user}}, []},
        with_errors_logged(fun() -> shigoto_db:start_listener(?POOL, Config) end)
    ),
    ?assertEqual(undefined, whereis(?POOL)).

a_name_minato_keeps_for_itself_is_no_pool() ->
    [
        ?assertEqual({error, {reserved_name, Name}}, shigoto_db:start_pool(Name, connection()))
     || Name <- [minato_overdue, minato_sup]
    ].

%% As written, apart from the name of the host, the database, the user and
%% the password, which keep the spellings and the types shigoto has always
%% taken. `pool_size` is the pool's and no part of a connection.
every_option_of_a_minato_connection_is_handed_on() ->
    Password = fun() -> ~"secret" end,
    AsWritten = #{
        port => 6543,
        parameters => #{~"application_name" => ~"shigoto"},
        ssl => true,
        ssl_options => [{verify, verify_peer}],
        channel_binding => require,
        auth => [scram_sha_256],
        connect_timeout => 1000,
        timeout => 60000,
        cancel_timeout => 2000,
        socket_options => [{send_timeout, 30000}],
        transport => inet,
        prepared_statements => 0,
        frame_opts => #{max_message_length => 1048576}
    },
    ?assertEqual(
        {ok, AsWritten#{
            host => "db.internal", database => ~"jobs", user => ~"shigoto", password => "secret"
        }},
        shigoto_db:connection(AsWritten#{
            hostname => ~"db.internal",
            database => jobs,
            username => "shigoto",
            password => "secret",
            pool_size => 3
        })
    ),
    ?assertEqual(
        {ok, #{host => "db.internal", user => ~"shigoto", password => Password}},
        shigoto_db:connection(#{host => 'db.internal', user => shigoto, password => Password})
    ),
    [
        ?assertEqual(
            {ok, #{user => ~"shigoto", password => Where}},
            shigoto_db:connection(#{user => shigoto, password => Given})
        )
     || {Given, Where} <- [
            {{env, "PGPASSWORD"}, {env, "PGPASSWORD"}},
            {{env, ~"PGPASSWORD"}, {env, "PGPASSWORD"}},
            {{env, 'PGPASSWORD'}, {env, "PGPASSWORD"}},
            {{env, ~"PGä"}, {env, "PGä"}},
            {{file, "/run/secrets/db"}, {file, "/run/secrets/db"}},
            {{file, 'secret.txt'}, {file, "secret.txt"}},
            {"päss€", "päss€"}
        ]
    ],
    ?assertMatch(
        {ok, #{user := ~"användare€", database := ~"bas€"}},
        shigoto_db:connection(#{user => "användare€", database => "bas€"})
    ).

%% A password minato cannot use is refused without its value; a conversion
%% here would raise with the password in the stacktrace.
a_password_minato_cannot_use_is_refused() ->
    [
        ?assertEqual(
            {Given, {error, {invalid_option, password}}},
            {Given, shigoto_db:connection(#{user => shigoto, password => Given})}
        )
     || Given <- [
            [$s, $e, $c | not_a_list()],
            [16#110000, $x],
            {env, ""},
            {env, "PG=PASSWORD"},
            {env, 42},
            {env, <<255>>},
            {file, ""},
            {file, 42},
            false,
            undefined,
            secret
        ]
    ],
    [
        ?assertEqual(
            {Key, {error, {invalid_option, Key}}},
            {Key, shigoto_db:connection(#{user => shigoto, Key => Value})}
        )
     || {Key, Value} <- [
            {user, [$a | not_a_list()]},
            {user, [~"a", b]},
            {database, [$d | not_a_list()]},
            {database, [16#110000]}
        ]
    ].

a_refused_password_starts_nothing_and_is_not_logged() ->
    ok = shigoto_log_probe:attach(),
    try
        [
            begin
                Config = (nowhere())#{password => Password},
                ?assertEqual(
                    {error, {invalid_option, password}}, shigoto_db:start_pool(?POOL, Config)
                ),
                ?assertEqual(
                    {error, {invalid_option, password}}, shigoto_db:start_listener(?POOL, Config)
                ),
                ?assertEqual(undefined, whereis(?POOL))
            end
         || Password <- ["tok-SECRET" ++ [16#110000], ["tok-SECRET" | not_a_list()]]
        ],
        Proplist = not_a_map(maps:to_list((nowhere())#{password => "tok-SECRET"})),
        ?assertEqual(
            {error, {invalid_option, not_a_map}}, shigoto_db:start_pool(?POOL, Proplist)
        ),
        ?assertEqual(
            {error, {invalid_option, not_a_map}}, shigoto_db:start_listener(?POOL, Proplist)
        )
    after
        shigoto_log_probe:detach()
    end,
    ?assertEqual(nomatch, string:find(io_lib:format("~0tp", [logged()]), "tok-SECRET")).

logged() ->
    receive
        {log, _Level, Report} -> [Report | logged()]
    after 100 -> []
    end.

-spec not_a_map(list()) -> dynamic().
not_a_map(List) -> List.

-spec not_a_list() -> dynamic().
not_a_list() -> ret.

an_option_handed_on_is_one_minato_can_refuse() ->
    [
        begin
            ?assertEqual(
                {Key, {{error, {invalid_option, Key}}, []}},
                {Key,
                    with_errors_logged(fun() ->
                        shigoto_db:start_pool(?POOL, (connection())#{Key => Value})
                    end)}
            ),
            ?assertEqual(
                {Key, {error, {invalid_option, Key}}},
                {Key, shigoto_db:start_listener(?POOL, (connection())#{Key => Value})}
            )
        end
     || {Key, Value} <- [
            {timeout, "5000"},
            {connect_timeout, -1},
            {cancel_timeout, soon},
            {channel_binding, required},
            {auth, scram_sha_256}
        ]
    ].

%% `sslmode` is libpq's and `ssl_optons` is misspelt: neither is read, so
%% whoever wrote them believes the connection has what they set. Nothing is
%% started, and the reason names the key and holds no value, nor a key that
%% is not an atom.
a_key_nothing_reads_is_refused_by_name() ->
    [
        begin
            Config = maps:merge(nowhere(), Extra),
            ?assertEqual({Extra, {error, Reason}}, {Extra, shigoto_db:start_pool(?POOL, Config)}),
            ?assertEqual(undefined, whereis(?POOL)),
            ?assertEqual(
                {Extra, {error, Reason}}, {Extra, shigoto_db:start_listener(?POOL, Config)}
            ),
            ?assertEqual(undefined, whereis(?POOL))
        end
     || {Extra, Reason} <- [
            {#{sslmode => ~"require_and_verify"}, {invalid_option, sslmode}},
            {#{ssl_optons => [{cacertfile, "/secret/ca.pem"}]}, {invalid_option, ssl_optons}},
            {#{~"secret_password" => true}, {invalid_option, not_an_atom}},
            {#{"secret_host" => true}, {invalid_option, not_an_atom}}
        ]
    ].

every_key_kura_postgres_reads_is_taken() ->
    Keys = kura_pool_minato:kura_keys(),
    ?assertMatch([_ | _], Keys),
    ?assertMatch(
        {ok, #{user := ~"postgres"}},
        shigoto_db:connection(maps:merge(maps:from_keys(Keys, x), nowhere()))
    ).

%% Every key shigoto or minato reads, and the keys of a kura repo's
%% configuration, which is a map people hand to shigoto as it is.
a_key_of_a_pool_or_of_a_kura_repo_is_taken() ->
    Config = (nowhere())#{
        hostname => "localhost",
        username => "postgres",
        parameters => #{~"application_name" => ~"shigoto"},
        ssl => false,
        channel_binding => disable,
        auth => [scram_sha_256],
        connect_timeout => 1000,
        timeout => 60000,
        cancel_timeout => 2000,
        socket_options => [{send_timeout, 30000}],
        transport => inet,
        prepared_statements => 0,
        frame_opts => #{max_message_length => 1048576},
        pool_size => 1,
        pool => my_repo,
        pool_module => kura_pool_minato,
        driver_module => kura_driver_minato,
        backend => kura_backend_postgres,
        dialect => kura_dialect_pg,
        read_only => false,
        replicas => [],
        uuid_version => v7,
        require_tenant => true,
        encryption => #{},
        keyring => kura_keyring_env,
        encryption_write_format => v2,
        strict_assoc_cast => true,
        strict_locks => true,
        telemetry_error_detail => false,
        max_page_size => 100,
        log => false,
        migration_lock_timeout => 5000,
        migration_lock_retry_interval => 100,
        ensure_database => false,
        migration_pool_ready_timeout => 5000,
        migration_pool_ready_interval => 100,
        pg_types => [],
        query_cache_max_memory => 1048576,
        query_cache_max_entry_size => 4096,
        queue_target => 50,
        queue_interval => 1000
    },
    {ok, _} = shigoto_db:start_pool(?POOL, Config),
    ok = minato:stop_pool(?POOL),
    {ok, _} = shigoto_db:start_listener(?POOL, Config),
    ok = minato:stop_listener(?POOL).

%% A port nothing listens on: a pool and a listener start without a server.
nowhere() ->
    (connection())#{port => 1}.

connection() ->
    #{host => "localhost", database => "shigoto_test", user => "postgres", password => "root"}.

%% What `Fun` answers, with every report logged as an error while it ran.
with_errors_logged(Fun) ->
    ok = shigoto_log_probe:attach(),
    try
        Answer = Fun(),
        {Answer, errors_logged()}
    after
        shigoto_log_probe:detach()
    end.

errors_logged() ->
    receive
        {log, error, Report} -> [Report | errors_logged()];
        {log, _Level, _Report} -> errors_logged()
    after 0 -> []
    end.

answering(Answer) ->
    Connection = spawn_link(fun() -> answer(Answer) end),
    erlang:put({{shigoto_db, holder}, ?POOL}, Connection).

answer(Answer) ->
    receive
        {run, From, Tag, _SQL, _Params, _Opts} ->
            From ! {Tag, Answer},
            answer(Answer)
    end.
