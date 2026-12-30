-module(polis). 
-behaviour(gen_server). 
-include("records.hrl").

-export([start/1,start/0,stop/0,init/2,create/0,reset/0]). 
-export([init/1, handle_call/3, handle_cast/2, handle_info/2,terminate/2, code_change/3]). 


-record(state,{}). 


start() -> 
	case whereis(polis) of 
		undefined -> 
			gen_server:start(?MODULE, {}, []); 
		Polis_PId -> 
			io:format("Polis:~p is already running on this node.~n",[Polis_PId]) 
	end. 

start(Start_Parameters) -> 
	gen_server:start(?MODULE, Start_Parameters, []). 
init(Pid,InitState)-> 
	gen_server:cast(Pid,{init,InitState}). 

stop()-> 
	case whereis(polis) of 
		undefined -> 
			io:format("Polis cannot be stopped, it is not online~n"); 
		Polis_PId -> 
			gen_server:cast(Polis_PId,{stop,normal})
	end.

init({}) -> 
	rand:seed(exsss), 
	process_flag(trap_exit,true), 
	register(polis,self()), 
	%io:format("Parameters:~p~n",[{Mods,PublicScapes}]), 
	case mnesia:start() of
        ok -> 
            io:format("Mnesia started successfully.~n");
        {error, Reason} -> 
            io:format("Error starting Mnesia: ~p~n", [Reason]),
            exit(mnesia_failed)
    end,
	CriticalTables = [population, specie, agent, cortex, sensor, actuator, neuron, substrate],
	case mnesia:wait_for_tables(CriticalTables, 20000) of
        ok ->
            io:format("Mnesia is ready. Starting Visor...~n");
        {error, timeout} ->
            io:format("Error: Mnesia tables failed to load within the timeout.~n"),
            exit(mnesia_timeout);
        {error, Reason1} ->
            io:format("Error waiting for Mnesia: ~p~n", [Reason1]),
            exit(mnesia_error)
    end,
	io:format("******** Polis: ##MATHEMA## is now online.~n"), 
	InitState = #state{}, 
	{ok, InitState}. 
 
handle_call({stop,normal},_From, State)-> 
	{stop, normal, State}; 
handle_call({stop,shutdown},_From,State)-> 
	{stop, shutdown, State}.

handle_cast({init,InitState},_State)-> 
	{noreply,InitState}; 
handle_cast({stop,normal},State)-> 
	{stop, normal,State}; 
handle_cast({stop,shutdown},State)-> 
	{stop, shutdown, State}.

handle_info(_Info, State) ->
    {noreply, State}.

terminate(Reason, S) -> 
	io:format("******** Polis: ##MATHEMA## is now offline, terminated with reason:~p~n",[Reason]), 
	ok. 

code_change(_OldVsn, State, _Extra) -> 
    {ok, State}.

create()-> 
	mnesia:create_schema([node()]), 
	mnesia:start(), 
	mnesia:create_table(population,[{disc_copies, [node()]},{type,set},{attributes, record_info(fields,population)}]), 
	mnesia:create_table(specie,[{disc_copies, [node()]},{type,set},{attributes, record_info(fields,specie)}]),
	mnesia:create_table(agent,[{disc_copies, [node()]},{type,set},{attributes, record_info(fields,agent)}]), 
	mnesia:create_table(cortex,[{disc_copies, [node()]},{type,set},{attributes, record_info(fields,cortex)}]), 
	mnesia:create_table(neuron,[{disc_copies, [node()]},{type,set},{attributes, record_info(fields,neuron)}]),
	mnesia:create_table(sensor,[{disc_copies, [node()]},{type,set},{attributes, record_info(fields,sensor)}]), 
	mnesia:create_table(actuator,[{disc_copies, [node()]},{type,set},{attributes, record_info(fields,actuator)}]),
	mnesia:create_table(substrate,[{disc_copies, [node()]},{type,set},{attributes, record_info(fields,substrate)}]).
 
reset()-> 
	mnesia:stop(), 
	ok = mnesia:delete_schema([node()]), 
	polis:create().

