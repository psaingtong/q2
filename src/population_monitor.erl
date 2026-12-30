-module(population_monitor).
-behaviour(gen_server).
-include("records.hrl").
%% API
-export([start_link/1,start_link/0,start/1,start/0,stop/0,init/2]).
%% gen_server callbacks
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3,create_MutantAgentCopy/1, create_specie/3, continue/0, continue/1, init_population/2, extract_AgentIds/2,delete_population/1]).
-define(INIT_CONSTRAINTS,[#constraint{morphology=Morphology,connection_architecture=CA, population_evo_alg_f=generational,neural_pfns=[],agent_encoding_types=[substrate]} || Morphology<-[csi],CA<-[recurrent]]).
-record(state,{
	op_mode = gt,
	population_id = test,
	activeAgent_IdPs = [],
	agent_ids = [],
	tot_agents,
	agents_left,
	op_tag,
	agent_summaries = [],
	pop_gen = 0,
	eval_acc = 0,
	cycle_acc = 0,
	time_acc = 0,
	tot_evaluations = 0,
	step_size,
	goal_status,
	evolutionary_algorithm,
	fitness_postprocessor,
	selection_algorithm,
	best_fitness,
	survival_percentage = 0.5,
	specie_size_limit = 4,
	init_specie_size = 2,
	polis_id = mathema,
	generation_limit = 500,
	evaluations_limit = 1000,
	fitness_goal = 1111.0,
	benchmarker_pid,  
	goal_reached=false
}).
start_link(Start_Parameters) ->
	gen_server:start_link(?MODULE, Start_Parameters, []).

start(Start_Parameters) -> 
	gen_server:start(?MODULE, Start_Parameters, []).
	
start_link() ->
	gen_server:start_link(?MODULE, [], []).
    
start() -> 
	init_population(#state{},?INIT_CONSTRAINTS).

stop() ->
	gen_server:cast(monitor,{stop,normal}).
	
init(Pid,InitState)->
	gen_server:cast(Pid,{init,InitState}).

init(S) ->
    process_flag(trap_exit, true),
    register(monitor, self()),
    Population_Id = S#state.population_id,
    OpMode = S#state.op_mode,

    Agent_Ids = extract_AgentIds(Population_Id, all),
    ActiveAgent_IdPs = summon_agents(OpMode, Agent_Ids),
    P = genotype:dirty_read({population, Population_Id}),
    T = P#population.trace,
    TotEvaluations = T#trace.tot_evaluations,
    CurrentGen = length(T#trace.stats),
    State = S#state{
        population_id = Population_Id,
        activeAgent_IdPs = ActiveAgent_IdPs,
        tot_agents = length(Agent_Ids),
        agents_left = length(Agent_Ids),
        op_tag = continue,
        evolutionary_algorithm = P#population.evo_alg_f,
        fitness_postprocessor = P#population.fitness_postprocessor_f,
        selection_algorithm = P#population.selection_f,
        best_fitness = 0,
        step_size = T#trace.step_size,
        pop_gen = CurrentGen,
        tot_evaluations = TotEvaluations
    },
    io:format("Initial Tot Evaluations:~p~n",[TotEvaluations]),
    [put({evaluations, Specie_Id}, 0) || Specie_Id <- P#population.specie_ids],
    {ok, State}.
handle_call({stop,normal},_From, S)->
	ActiveAgent_IdPs = S#state.activeAgent_IdPs,
	[Agent_PId ! {self(),terminate} || {_DAgent_Id,Agent_PId}<-ActiveAgent_IdPs],
	{stop, normal, S};
handle_call({stop,shutdown},_From,State)->
	{stop, shutdown, State}.
handle_cast({Agent_Id,terminated,Fitness},S) when S#state.evolutionary_algorithm == generational ->
	TotProcs = length(processes()),
    	TotMemMB = erlang:memory(total) / (1024 * 1024),
    	io:format("[PM MONITOR] Agent:~p terminated | Active Procs: ~p | Total Mem: ~p MB~n", 
              [Agent_Id, TotProcs, TotMemMB]),
	Population_Id = S#state.population_id,
	OpTag = S#state.op_tag,
	OpMode = S#state.op_mode,
	AgentsLeft = S#state.agents_left,
	io:format("OpTag:~p .~n",[OpTag]),
	case (AgentsLeft-1) =< 0 of
		true ->
			mutate_population(Population_Id,S#state.specie_size_limit,S#state.fitness_postprocessor,S#state.selection_algorithm),
			U_PopGen = S#state.pop_gen+1,
			io:format("Population Generation:~p Ended.~n~n~n",[U_PopGen]),
			case OpTag of
				continue ->
					Specie_Ids = (genotype:dirty_read({population,Population_Id}))#population.specie_ids,
					SpecFitList=[(genotype:dirty_read({specie,Specie_Id}))#specie.fitness || Specie_Id <- Specie_Ids],
					BestFitness=lists:nth(1,lists:reverse(lists:sort([MaxFitness || {_,_,MaxFitness,_} <- SpecFitList]))),
					Generation_Limit=S#state.generation_limit,
					Evaluation_Limit=S#state.evaluations_limit,
					Fitness_Goal=S#state.fitness_goal,
					case (U_PopGen >= Generation_Limit) or (S#state.tot_evaluations >= Evaluation_Limit) or (BestFitness >= Fitness_Goal) or S#state.goal_reached of
						true ->%ENDING_CONDITION_REACHED
					        io:format("OpTag continue true .~n"),
							Agent_Ids = extract_AgentIds(Population_Id,all),
							TotAgents=length(Agent_Ids),
							U_S=S#state{agent_ids=Agent_Ids, tot_agents=TotAgents, agents_left=TotAgents, pop_gen=U_PopGen},
							{stop,normal,U_S};
						false ->%IN_PROGRESS 						
							io:format("OpTag continue false .~n"),
							Agent_Ids = extract_AgentIds(Population_Id,all),
							
							U_ActiveAgent_IdPs=summon_agents(OpMode,Agent_Ids),
							
							TotAgents=length(Agent_Ids),
							case TotAgents > 0 of
								true ->
									U_S=S#state{activeAgent_IdPs=U_ActiveAgent_IdPs, tot_agents=TotAgents, agents_left=TotAgents, pop_gen=U_PopGen},
									{noreply,U_S};
								_->
									io:format("********* Shutting down Population Monitor~n"),
									U_S = S#state{agents_left = 0,pop_gen=U_PopGen},
									{stop,normal,U_S}
							end		
					end;
				done ->
					io:format("Shutting down Population Monitor~n"),
					U_S = S#state{agents_left = 0,pop_gen=U_PopGen},
					{stop,normal,U_S};
				pause ->
					io:format("Population Monitor has paused.~n"),
					U_S = S#state{agents_left=0,pop_gen=U_PopGen},
					{noreply,U_S}
			end;
		false ->
			io:format("Agents Left:~p~n",[AgentsLeft-1]),
			ActiveAgent_IdPs = S#state.activeAgent_IdPs,
			U_ActiveAgent_Ids = lists:keydelete(Agent_Id,1,ActiveAgent_IdPs),
			U_S = S#state{activeAgent_IdPs = U_ActiveAgent_Ids,agents_left = AgentsLeft-1},
			{noreply,U_S}
	end;
handle_cast({op_tag,pause},S) when S#state.op_tag == continue ->
	U_S = S#state{op_tag = pause},
	{noreply,U_S};
handle_cast({op_tag,continue},S) when S#state.op_tag == pause ->
	Population_Id = S#state.population_id,
	OpMode = S#state.op_mode,
	Agent_Ids = extract_AgentIds(Population_Id,all),
	U_ActiveAgent_IdPs=summon_agents(OpMode,Agent_Ids),
	TotAgents=length(Agent_Ids),
	U_S=S#state{activeAgent_IdPs=U_ActiveAgent_IdPs,tot_agents=TotAgents,agents_left=TotAgents,op_tag=continue},
	{noreply,U_S};
handle_cast({From,evaluations,Specie_Id,AEA,AgentCycleAcc,AgentTimeAcc},S)->
	AgentEvalAcc = case S#state.goal_reached of
		true ->
			0;
		false ->
			AEA
	end,
	Eval_Acc = S#state.eval_acc,
	U_EvalAcc = S#state.eval_acc+AgentEvalAcc,
	U_CycleAcc = S#state.cycle_acc+AgentCycleAcc,
	U_TimeAcc = S#state.time_acc+AgentTimeAcc,
	U_TotEvaluations = S#state.tot_evaluations + AgentEvalAcc,
	SEval_Acc=get({evaluations,Specie_Id}),
	put({evaluations,Specie_Id},SEval_Acc+AgentEvalAcc),
	case Eval_Acc rem S#state.step_size of
		0 ->
			io:format("Evaluations/Step:~p~n",[Eval_Acc]);
		_ ->
			done
	end,
	U_S=case U_EvalAcc >= S#state.step_size of
		true ->
			gather_STATS(S#state.population_id,U_EvalAcc,S#state.op_mode),
			Population_Id = S#state.population_id,
			P = genotype:dirty_read({population,Population_Id}),
			T = P#population.trace,
			TotEvaluations=T#trace.tot_evaluations,
			%io:format("Tot Evaluations:~p~n",[TotEvaluations]),
			S#state{eval_acc=0, cycle_acc=0, time_acc=0, tot_evaluations=U_TotEvaluations};
		false ->
			S#state{eval_acc=U_EvalAcc,cycle_acc=U_CycleAcc,time_acc=U_TimeAcc,tot_evaluations=U_TotEvaluations}
	end,
	{noreply,U_S};
handle_cast({_From,goal_reached},S)->
	U_S=S#state{goal_reached=true},
	{noreply,U_S};

handle_cast({_From,print_TRACE},S)->
	Population_Id = S#state.population_id,
	P = genotype:dirty_read({population,Population_Id}),
	io:format("******** TRACE ********:~n~p~n",[P#population.trace]),
	{noreply,S};

handle_cast({init,InitState},_State)->
	{noreply,InitState};
handle_cast({stop,normal},State)->
	{stop, normal,State};
handle_cast({stop,shutdown},State)->
	{stop, shutdown, State}.

handle_info(_Info, State) ->
    {noreply, State}.

terminate(Reason, S) ->
	case S of
		[] ->
			io:format("******** Population_Monitor shut down with Reason:~p, with State: []~n",[Reason]);
		_ ->
			OpMode = S#state.op_mode,
			OpTag = S#state.op_tag,
			TotEvaluations=S#state.tot_evaluations,
			Population_Id = S#state.population_id,
			case TotEvaluations < 500 of
				true ->%So that there is at least one stat in the stats list.
					gather_STATS(Population_Id,0,OpMode);
				false ->
					ok
			end,
			P = genotype:dirty_read({population,Population_Id}),
			T = P#population.trace,
			U_T = T#trace{tot_evaluations=TotEvaluations},
			U_P = P#population{trace=U_T},
			genotype:write(U_P),
			io:format("******** TRACE START ********~n"),
			io:format("~p~n",[U_T]),
			io:format("******** ^^^^ TRACE END ^^^^ ********~n"),
			io:format("******** Population_Monitor:~p shut down with Reason:~p OpTag:~p, while in OpMode:~p~n",[Population_Id,Reason,OpTag,OpMode]),
			io:format("******** Tot Agents:~p Population Generation:~p Tot_Evals:~p~n",[S#state.tot_agents,S#state.pop_gen,S#state.tot_evaluations]),
			case S#state.benchmarker_pid of
				undefined ->
					ok;
				PId ->
					PId ! {S#state.population_id,completed,U_T}
			end
	end.
code_change(_OldVsn, State, _Extra) ->
    {ok, State}.


extract_AgentIds(Population_Id,AgentType)->
	P = genotype:dirty_read({population,Population_Id}),
	Specie_Ids = P#population.specie_ids,
	case AgentType of
		champions ->
			extract_ChampionAgentIds(Specie_Ids,[]);
		all ->
			extract_AllAgentIds(Specie_Ids,[])
	end.
extract_ChampionAgentIds([Specie_Id|Specie_Ids],Acc)->
	S = genotype:dirty_read({specie,Specie_Id}),
	ChampionAgent_Ids = S#specie.champion_ids,
	extract_ChampionAgentIds(Specie_Ids,lists:append(ChampionAgent_Ids,Acc));
extract_ChampionAgentIds([],Acc)->
	Acc.
extract_AllAgentIds([Specie_Id|Specie_Ids],Acc)->
	extract_AllAgentIds(Specie_Ids,lists:append(extract_SpecieAgentIds(Specie_Id),Acc));
extract_AllAgentIds([],Acc)->
	Acc.
extract_SpecieAgentIds(Specie_Id)->
	S = genotype:dirty_read({specie,Specie_Id}),
	S#specie.agent_ids.
summon_agents(OpMode,Agent_Ids)->
	summon_agents(OpMode,Agent_Ids,[]).
summon_agents(OpMode,[Agent_Id|Agent_Ids],Acc)->
	%io:format("Agent_Id:~p~n",[Agent_Id]),
	Agent_PId = exoself:start(Agent_Id,self()),
	%Agent_PId =[],
	summon_agents(OpMode,Agent_Ids,[{Agent_Id,Agent_PId}|Acc]);
summon_agents(_OpMode,[],Acc)->
	Acc.

init_population(Init_State,Specie_Constraints)->
	rand:seed(exsss),
	Population_Id = Init_State#state.population_id,
	F = fun()->
		case genotype:read({population,Population_Id}) of
			undefined ->
				create_Population(Population_Id,Init_State#state.init_specie_size,Specie_Constraints);
			_ ->
				ok
		end
	end,
	Result = mnesia:transaction(F),
	case Result of
		{atomic,_} ->
			population_monitor:start(Init_State);
		Error ->
			io:format("******** ERROR in PopulationMonitor:~p~n",[Error])
	end.


create_Population(Population_Id,SpecieSize,Specie_Constraints)->
	Specie_Ids = [create_specie(Population_Id,SpecCon,origin,SpecieSize) || SpecCon <- Specie_Constraints],
	[C|_]=Specie_Constraints,
	Population = #population{
		id = Population_Id,
		specie_ids = Specie_Ids,
		evo_alg_f = C#constraint.population_evo_alg_f,
		fitness_postprocessor_f = C#constraint.population_fitness_postprocessor_f,
		selection_f = C#constraint.population_selection_f
	},
	genotype:write(Population).
create_specie(Population_Id,SpeCon,Fingerprint)->
	Specie_Id = genotype:generate_UniqueId(),
	create_specie(Population_Id,Specie_Id,0,[],SpeCon,Fingerprint).
create_specie(Population_Id,SpeCon,Fingerprint,SpecieSize)->
	Specie_Id = genotype:generate_UniqueId(),
	create_specie(Population_Id,Specie_Id,SpecieSize,[],SpeCon,Fingerprint).
create_specie(Population_Id,Specie_Id,0,IdAcc,SpeCon,Fingerprint)->
	io:format("Specie_Id:~p Morphology:~p~n",[Specie_Id,SpeCon#constraint.morphology]),
	Specie = #specie{
		id = Specie_Id,
		population_id = Population_Id,
		fingerprint = Fingerprint,
		constraint = SpeCon,
		agent_ids = IdAcc
	},
	genotype:write(Specie),
	Specie_Id;
create_specie(Population_Id,Specie_Id,Agent_Index,IdAcc,SpeCon,Fingerprint)->
	Agent_Id = {genotype:generate_UniqueId(),agent},
	genotype:construct_Agent(Specie_Id,Agent_Id,SpeCon),
	create_specie(Population_Id,Specie_Id,Agent_Index-1,[Agent_Id|IdAcc],SpeCon,Fingerprint).

continue()->
    rand:seed(exsss),
    population_monitor:start(#state{op_mode = [gt,benchmark]}).
continue(Population_Id)->
    rand:seed(exsss),
    S = #state{population_id=Population_Id,op_mode = [gt,benchmark]},
    population_monitor:start(S).
mutate_population(Population_Id,KeepTot,Fitness_Postprocessor,Selection_Algorithm)->
	NeuralEnergyCost = calculate_EnergyCost(Population_Id),
	F = fun()->
		P = genotype:read({population,Population_Id}),
		Specie_Ids = P#population.specie_ids,
		[mutate_Specie(Specie_Id,KeepTot,NeuralEnergyCost,Fitness_Postprocessor,Selection_Algorithm) || Specie_Id <- Specie_Ids]
	end,
	{atomic,_} = mnesia:transaction(F).
mutate_Specie(Specie_Id,PopulationLimit,NeuralEnergyCost,Fitness_Postprocessor_Name,Selection_Algorithm_Name)->
	S = genotype:dirty_read({specie,Specie_Id}),
	{AvgFitness,Std,MaxFitness,MinFitness} = calculate_SpecieFitness({specie,S}),
	Agent_Ids = S#specie.agent_ids,
	Sorted_AgentSummaries = lists:reverse(lists:sort(construct_AgentSummaries(Agent_Ids,[]))),
	io:format("Using: Fitness Postprocessor:~p Selection Algorirthm:~p~n",[Fitness_Postprocessor_Name,Selection_Algorithm_Name]),
	ProperlySorted_AgentSummaries = fitness_postprocessor:Fitness_Postprocessor_Name(Sorted_AgentSummaries),
	{NewGenAgent_Ids,TopAgent_Ids} = selection_algorithm:Selection_Algorithm_Name(ProperlySorted_AgentSummaries,NeuralEnergyCost,PopulationLimit),
	{FList,_TNList,_AgentIds}=lists:unzip3(Sorted_AgentSummaries),
	[TopFitness|_] = FList,
	{Factor,Fitness}=S#specie.innovation_factor,
	U_InnovationFactor = case TopFitness > Fitness of
		true ->
			{0,TopFitness};
		false ->
			{Factor-1,Fitness}
	end,
	genotype:write(S#specie{
		agent_ids = NewGenAgent_Ids,
		champion_ids = TopAgent_Ids,
		fitness = {AvgFitness,Std,MaxFitness,MinFitness},
		innovation_factor = U_InnovationFactor}).
construct_AgentSummaries([Agent_Id|Agent_Ids],Acc)->
	A = genotype:dirty_read({agent,Agent_Id}),
	construct_AgentSummaries(Agent_Ids,[{A#agent.fitness,length((genotype:dirty_read({cortex,A#agent.cx_id}))#cortex.neuron_ids),Agent_Id}|Acc]);
construct_AgentSummaries([],Acc)->
	Acc.
create_MutantAgentCopy(Agent_Id)->
	AgentClone_Id = genotype:clone_Agent(Agent_Id),
	%io:format("AgentClone_Id:~p~n",[AgentClone_Id]),
	genome_mutator:mutate(AgentClone_Id),
	AgentClone_Id.

create_MutantAgentCopy(Agent_Id, safe) ->
    A = genotype:dirty_read({agent, Agent_Id}),
    
    AgentClone_Id = genotype:clone_Agent(Agent_Id),
    case genotype:dirty_read({agent, AgentClone_Id}) of
        undefined -> ok;
        AgentClone -> genotype:dirty_write(AgentClone)
    end,

    SpecieRecord = genotype:dirty_read({specie, A#agent.specie_id}),
    Agent_Ids = SpecieRecord#specie.agent_ids,
    genotype:dirty_write(SpecieRecord#specie{agent_ids = [AgentClone_Id | Agent_Ids]}),
    
    io:format("AgentClone_Id:~p~n", [AgentClone_Id]),
    
    genome_mutator:mutate(AgentClone_Id),
    AgentClone_Id.
delete_population(Population_Id)->
	P = genotype:dirty_read({population,Population_Id}),
	Specie_Ids = P#population.specie_ids,
	[delete_specie(Specie_Id) || Specie_Id <- Specie_Ids],
	mnesia:delete({population,Population_Id}).
delete_specie(Specie_Id)->
	S = genotype:dirty_read({specie,Specie_Id}),
	Agent_Ids = S#specie.agent_ids,
	[genotype:delete_Agent(Agent_Id) || Agent_Id <- Agent_Ids],
	mnesia:delete({specie,Specie_Id}).

calculate_EnergyCost(Population_Id)->
	Agent_Ids = extract_AgentIds(Population_Id,all),
	TotEnergy = lists:sum([extract_AgentFitness(Agent_Id) || Agent_Id<-Agent_Ids]),
	TotNeurons = lists:sum([extract_AgentTotNeurons(Agent_Id) || Agent_Id <- Agent_Ids]),
	EnergyCost = TotEnergy/TotNeurons,
	EnergyCost.
extract_AgentTotNeurons(Agent_Id)->
	A = genotype:dirty_read({agent,Agent_Id}),
	Cx = genotype:dirty_read({cortex,A#agent.cx_id}),
	Neuron_Ids = Cx#cortex.neuron_ids,
	length(Neuron_Ids).
	
extract_AgentFitness(Agent_Id)->
	A = genotype:dirty_read({agent,Agent_Id}),
	A#agent.fitness.

calculate_PopulationFitness(Population_Id,[Specie_Id|Specie_Ids],AvgFAcc,MaxFAcc,MinFAcc)->
	{AvgFitness,Std,MaxF,MinF}=calculate_SpecieFitness(Specie_Id),
	case get({fitness,Specie_Id}) of
		undefined ->
			put({fitness,Specie_Id},[{AvgFitness,Std}]);
		PrevGenFitness->
			put({fitness,Specie_Id},[{AvgFitness,Std}|PrevGenFitness])
	end,
	calculate_PopulationFitness(Population_Id,Specie_Ids,[{Specie_Id,AvgFitness}|AvgFAcc],[{Specie_Id,MaxF}|MaxFAcc],[{Specie_Id,MinF}|MinFAcc]);
calculate_PopulationFitness(_Population_Id,[],AvgFAcc,MaxFAcc,MinFAcc)->
	{AvgFAcc,MaxFAcc,MinFAcc}.
calculate_SpecieFitness({specie,S})->
	Agent_Ids = S#specie.agent_ids,
	FitnessAcc = calculate_fitness(Agent_Ids),
	Sorted_FitnessAcc=lists:sort(FitnessAcc),
	case Sorted_FitnessAcc of
		[] ->
			MinFitness = 0,
			MaxFitness = 0,
			AvgFitness = 0,
			Std = inf;
		[MinFitness] ->
			MaxFitness = MinFitness,
			AvgFitness = MinFitness,
			Std = inf;
		_ ->
			[MinFitness|_] = Sorted_FitnessAcc,
			[MaxFitness|_] = lists:reverse(Sorted_FitnessAcc),
			AvgFitness = functions:avg(FitnessAcc),
			Std = functions:std(FitnessAcc)
	end,
	{AvgFitness,Std,MaxFitness,MinFitness};
calculate_SpecieFitness(Specie_Id)->
	S = genotype:dirty_read({specie,Specie_Id}),
	calculate_SpecieFitness({specie,S}).
calculate_fitness(Agent_Ids)->
	calculate_fitness(Agent_Ids,[]).
calculate_fitness([Agent_Id|Agent_Ids],FitnessAcc)->
	A = genotype:dirty_read({agent,Agent_Id}),
	case A#agent.fitness of
		undefined ->
			calculate_fitness(Agent_Ids,FitnessAcc);
		Fitness ->
			calculate_fitness(Agent_Ids,[Fitness|FitnessAcc])
	end;
calculate_fitness([],FitnessAcc)->
	FitnessAcc.
gather_STATS(Population_Id,EvaluationsAcc,OpMode)->
	io:format("Gathering Species STATS in progress~n"),
	TimeStamp = now(),
	F = fun() ->
		P = genotype:read({population,Population_Id}),
		T = P#population.trace,
		SpecieSTATS = [update_SpecieSTAT(Specie_Id,TimeStamp,OpMode) || Specie_Id<-P#population.specie_ids],
		PopulationSTATS = T#trace.stats,
		U_PopulationSTATS = [SpecieSTATS|PopulationSTATS],
		U_TotEvaluations = T#trace.tot_evaluations+EvaluationsAcc,
		U_Trace = T#trace{
			stats = U_PopulationSTATS,
			tot_evaluations=U_TotEvaluations
		},
		%io:format("Population Trace:~p~n",[U_Trace]),
		mnesia:write(P#population{trace=U_Trace})
	end,
	Result=mnesia:transaction(F),
	io:format("Result:~p~n",[Result]).
	
update_SpecieSTAT(Specie_Id,TimeStamp,OpMode)->
	Specie_Evaluations = get({evaluations,Specie_Id}),
	put({evaluations,Specie_Id},0),
	S = genotype:read({specie,Specie_Id}),
	{Avg_Neurons,Neurons_Std} = calculate_SpecieAvgNodes({specie,S}),
	{AvgFitness,Fitness_Std,MaxFitness,MinFitness} = calculate_SpecieFitness({specie,S}),
	SpecieDiversity = calculate_SpecieDiversity({specie,S}),
	
	STAT = #stat{
		morphology = (S#specie.constraint)#constraint.morphology,
		specie_id = Specie_Id,
		avg_neurons=Avg_Neurons,
		std_neurons=Neurons_Std,
		avg_fitness=AvgFitness,
		std_fitness=Fitness_Std,
		max_fitness=MaxFitness,
		min_fitness=MinFitness,
		avg_diversity=SpecieDiversity,
		evaluations = Specie_Evaluations,
		time_stamp=TimeStamp,
		gentest_fitness = run_GenTest(S,OpMode)
	},
	STATS = S#specie.stats,
	U_STATS = [STAT|STATS],
	mnesia:dirty_write(S#specie{stats=U_STATS}),
	STAT.

run_GenTest(S,benchmark)->
	TopAgent_Id = case S#specie.champion_ids of
		[Id] ->
				Id;
		[Id|_] ->
		Id;
		[]->
			void
	end,
	case TopAgent_Id of
		void ->
			0;
		_ ->
			Agent_PId=exoself:start(TopAgent_Id,self(),benchmark),
			receive
				{Agent_PId,benchmark_complete,Specie_Id,Fitness,Cycles,Time}->
					genotype:print(TopAgent_Id),
					Fitness
				%Msg ->
					%io:format("Msg:~p~n",[Msg])
			end
	end;
run_GenTest(_S,_)->
		0.
calculate_SpecieAvgNodes({specie,S})->
	Agent_Ids = S#specie.agent_ids,
	calculate_AvgNodes(Agent_Ids,[]);
calculate_SpecieAvgNodes(Specie_Id)->
	%io:format("calculate_SpecieAvgNodes(Specie_Id):~p~n",[Specie_Id]),
	S = genotype:read({specie,Specie_Id}),
	calculate_SpecieAvgNodes({specie,S}).
	
calculate_AvgNodes([Agent_Id | Agent_Ids], NAcc) ->
	case genotype:read({agent, Agent_Id}) of
		undefined ->
			calculate_AvgNodes(Agent_Ids, NAcc);
		A ->
			case genotype:read({cortex, A#agent.cx_id}) of
				undefined ->
					calculate_AvgNodes(Agent_Ids, NAcc);
				Cx ->
					Tot_Neurons = length(Cx#cortex.neuron_ids),
					calculate_AvgNodes(Agent_Ids, [Tot_Neurons | NAcc])
			end
	end;
calculate_AvgNodes([], []) ->
	{0, 0};
calculate_AvgNodes([], NAcc) ->
	{functions:avg(NAcc), functions:std(NAcc)}.
calculate_PopulationDiversity(Population_Id, [Specie_Id | Specie_Ids], Acc) ->
	Diversity = calculate_SpecieDiversity(Specie_Id),
	case get({diversity, Specie_Id}) of
		undefined ->
			put({diversity, Specie_Id}, [Diversity]);
		PrevGenDiversity ->
			put({diversity, Specie_Id}, [Diversity | PrevGenDiversity])
	end,
	calculate_PopulationDiversity(Population_Id, Specie_Ids, [{Specie_Id, Diversity} | Acc]);
calculate_PopulationDiversity(_Tot_Population_Id, [], Acc) ->
	Acc.

calculate_SpecieDiversity({specie, S}) ->
	Agent_Ids = S#specie.agent_ids,
	calculate_diversity(Agent_Ids);
calculate_SpecieDiversity(Specie_Id) ->
	S = genotype:dirty_read({specie, Specie_Id}),
	calculate_SpecieDiversity({specie, S}).
	
calculate_diversity(Agent_Ids) ->
	calculate_diversity(Agent_Ids, []).

calculate_diversity([Agent_Id | Agent_Ids], DiversityAcc) ->
	case genotype:read({agent, Agent_Id}) of
		undefined ->
			calculate_diversity(Agent_Ids, DiversityAcc);
		A ->
			Fingerprint = A#agent.fingerprint,
			U_DiversityAcc = (DiversityAcc -- [Fingerprint]) ++ [Fingerprint],
			calculate_diversity(Agent_Ids, U_DiversityAcc)
	end;
calculate_diversity([], DiversityAcc) ->
	length(DiversityAcc).

print_SpecieDiversity([Specie_Id|Specie_Ids])->
	S = genotype:dirty_read({specie,Specie_Id}),
	Morphology=(S#specie.constraint)#constraint.morphology,
	io:format("Specie id:~p~n Specie morphology:~p~n Diversity:~p~n",[Specie_Id,Morphology,get({diversity,Specie_Id})]),
	print_SpecieDiversity(Specie_Ids);
print_SpecieDiversity([])->
	done.

