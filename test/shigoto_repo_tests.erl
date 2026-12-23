-module(shigoto_repo_tests).
-include_lib("eunit/include/eunit.hrl").

up_to_32_binary_keys_is_the_text_json_encode_writes_test() ->
    [
        ?assertEqual(iolist_to_binary(json:encode(M)), shigoto_repo:encode_json(M))
     || N <- lists:seq(0, 32),
        M <- [flat(N), nested(N)]
    ].

atom_keys_are_sorted_whatever_order_the_atoms_were_made_in_test() ->
    _ = [list_to_atom(name(I)) || I <- lists:seq(12, 1, -1)],
    Names = [name(I) || I <- lists:seq(1, 12)],
    M = #{list_to_atom(N) => 1 || N <- Names},
    ?assertEqual(
        iolist_to_binary(json:encode(#{list_to_binary(N) => 1 || N <- Names})),
        shigoto_repo:encode_json(M)
    ).

more_than_32_keys_are_written_in_sorted_order_test() ->
    [
        begin
            Json = shigoto_repo:encode_json(M),
            ?assertEqual(lists:sort(keys(Json)), keys(Json)),
            ?assertEqual(json:decode(iolist_to_binary(json:encode(M))), json:decode(Json))
        end
     || N <- [2, 10, 33, 40, 100],
        M <- [flat(N), atoms(N)]
    ].

nested_maps_are_sorted_too_test() ->
    Json = shigoto_repo:encode_json(#{~"outer" => [flat(40)], ~"a" => flat(40)}),
    #{~"a" := A, ~"outer" := [Inner]} = json:decode(Json),
    ?assertEqual(flat(40), A),
    ?assertEqual(flat(40), Inner),
    {match, [Start]} = re:run(Json, ~"\"outer\":\\[", [{capture, first, index}]),
    {S, L} = Start,
    InnerJson = binary:part(Json, S + L, byte_size(Json) - S - L - 2),
    ?assertEqual(lists:sort(keys(InnerJson)), keys(InnerJson)).

encoded_json_is_passed_through_test() ->
    ?assertEqual(~"{\"b\":1,\"a\":2}", shigoto_repo:encode_json(~"{\"b\":1,\"a\":2}")).

-spec name(pos_integer()) -> string().
name(I) ->
    "shigoto_repo_tests_" ++ integer_to_list(I).

flat(N) ->
    #{integer_to_binary(I) => I || I <- lists:seq(1, N)}.

nested(N) ->
    #{integer_to_binary(I) => #{~"v" => I, ~"m" => flat(I rem 5)} || I <- lists:seq(1, N)}.

atoms(N) ->
    #{list_to_atom("k" ++ integer_to_list(I)) => [I, ~"x"] || I <- lists:seq(1, N)}.

%% The top-level keys of a JSON object, in the order written.
keys(Json) ->
    {match, Keys} = re:run(Json, ~"[{,]\"(k?[0-9]+)\":", [global, {capture, all_but_first, binary}]),
    [K || [K] <- Keys].
