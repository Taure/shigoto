-module(shigoto_urgent_worker).
-behaviour(shigoto_worker).

-export([perform/1, priority/0]).

perform(_Args) -> ok.

priority() -> binary_to_term(term_to_binary(101)).
