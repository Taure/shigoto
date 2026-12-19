-module(shigoto_priority_probe_worker).
-behaviour(shigoto_worker).

-export([perform/1, priority/0, middleware/0]).

perform(_Args) -> ok.

priority() -> 7.

middleware() -> [fun(Job, _Next) -> {ok, maps:get(priority, Job)} end].
