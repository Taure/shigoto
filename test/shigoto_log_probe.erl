-module(shigoto_log_probe).
-moduledoc "A logger handler that sends each report to the process that attached it.".

-export([attach/0, detach/0, log/2]).

attach() ->
    ok = logger:add_handler(?MODULE, ?MODULE, #{config => #{pid => self()}, level => all}).

detach() ->
    _ = logger:remove_handler(?MODULE),
    ok.

log(#{level := Level, msg := {report, Report}}, #{config := #{pid := Pid}}) ->
    Pid ! {log, Level, Report},
    ok;
log(#{level := Level, msg := {string, Text}}, #{config := #{pid := Pid}}) ->
    Pid ! {log, Level, {text, unicode:characters_to_binary(Text)}},
    ok;
log(#{level := Level, msg := {Format, Args}}, #{config := #{pid := Pid}}) ->
    Pid ! {log, Level, {text, unicode:characters_to_binary(io_lib:format(Format, Args))}},
    ok.
