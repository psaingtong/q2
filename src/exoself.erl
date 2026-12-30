 -module(exoself).
-include("records.hrl").
-export([start/1, start/2, prep/3,loop/2]).

-define(FIXED_STEPS, 500).
-record(state,{
	agent_id,
	generation,
	pm_pid,
	idsNpids,
	cx_pid,
	specie_id,
	spids=[],
	npids=[],
	nids=[],
	apids=[],
	scape_pids=[],
	highest_fitness=-1,
	eval_acc=0,
	cycle_acc=0,
	time_acc=0,
	max_attempts=10,
	attempt=1,
	tuning_duration_f,
	tuning_selection_f,
	annealing_parameter,
	perturbation_range,
	substrate_pid,
	cpp_pids=[],
	cep_pids=[],
	opmode
}).

start(Agent_Id)->
	case whereis(monitor) of
		undefined ->
			io:format("start(Agent_Id):: 'monitor' is not registered~n");
		PId ->
			start(Agent_Id,PId,gt)
	end.

start(Agent_Id,PM_PId)->
	start(Agent_Id,PM_PId,gt).

start(Agent_Id,PM_PId,OpMode)->
	spawn(exoself,prep,[Agent_Id,PM_PId,OpMode]).

prep(Agent_Id,PM_PId,OpMode)->
	rand:seed(exsss),
	IdsNPIds = ets:new(idsNpids,[set,private]), 
	A = genotype:dirty_read({agent,Agent_Id}),
	HeredityType = A#agent.heredity_type,
	Cx = genotype:dirty_read({cortex,A#agent.cx_id}),
	SIds = Cx#cortex.sensor_ids,
	AIds = Cx#cortex.actuator_ids,
	NIds = Cx#cortex.neuron_ids,
	ScapePIds = spawn_Scapes(IdsNPIds,SIds,AIds,Agent_Id),
	spawn_CerebralUnits(IdsNPIds,cortex,[Cx#cortex.id]),
	spawn_CerebralUnits(IdsNPIds,sensor,SIds),
	spawn_CerebralUnits(IdsNPIds,actuator,AIds),
	spawn_CerebralUnits(IdsNPIds,neuron,NIds),
	case A#agent.encoding_type of
		substrate ->
			Substrate_Id=A#agent.substrate_id,
			Substrate = genotype:dirty_read({substrate,Substrate_Id}),
			CPP_Ids = Substrate#substrate.cpp_ids,
			CEP_Ids = Substrate#substrate.cep_ids,
			spawn_CerebralUnits(IdsNPIds,substrate_cpp,CPP_Ids),
			spawn_CerebralUnits(IdsNPIds,substrate_cep,CEP_Ids),
			spawn_CerebralUnits(IdsNPIds,substrate,[Substrate_Id]),
			
			Substrate_PId=ets:lookup_element(IdsNPIds,Substrate_Id,2),
			link_SubstrateCPPs(CPP_Ids,IdsNPIds,Substrate_PId),
			link_SubstrateCEPs(CEP_Ids,IdsNPIds,Substrate_PId),
			SDensities = Substrate#substrate.densities,
			SPlasticity = Substrate#substrate.plasticity,
			SLinkform = Substrate#substrate.linkform,
			Sensors=[genotype:dirty_read({sensor,SId})||SId <- SIds],
			Actuators=[genotype:dirty_read({actuator,AId})||AId <- AIds],		
			CPP_PIds=[ets:lookup_element(IdsNPIds,Id,2)||Id<-CPP_Ids],
			CEP_PIds=[ets:lookup_element(IdsNPIds,Id,2)||Id<-CEP_Ids],
			Substrate_PId ! {self(),init,{Sensors,Actuators,[ets:lookup_element(IdsNPIds,Id,2)||Id<-SIds],[ets:lookup_element(IdsNPIds,Id,2)||Id<-AIds],CPP_PIds,CEP_PIds,SDensities,SPlasticity,SLinkform}};
		_ ->
			CPP_PIds=[],
			CEP_PIds=[],
			Substrate_PId = undefined
	end,
	link_Sensors(SIds,IdsNPIds,OpMode),
	link_Actuators(AIds,IdsNPIds,OpMode),
	link_Neurons(NIds,IdsNPIds,HeredityType),
	{SPIds,NPIds,APIds}=link_Cortex(Cx,IdsNPIds),
	Cx_PId = ets:lookup_element(IdsNPIds,Cx#cortex.id,2),
	{TuningDurationFunction,Parameter} = A#agent.tuning_duration_f,
	S = #state{
		agent_id=Agent_Id,
		generation=A#agent.generation,
		pm_pid=PM_PId,
		idsNpids=IdsNPIds,
		cx_pid=Cx_PId,
		specie_id=A#agent.specie_id,
		spids=SPIds,
		npids=NPIds,
		nids=NIds,
		apids=APIds,
		substrate_pid=Substrate_PId,
		cpp_pids = CPP_PIds,
		cep_pids = CEP_PIds,
		scape_pids=ScapePIds,
		max_attempts= tuning_duration:TuningDurationFunction(Parameter,NIds,A#agent.generation),
		tuning_selection_f=A#agent.tuning_selection_f,
		annealing_parameter=A#agent.annealing_parameter,
		tuning_duration_f=A#agent.tuning_duration_f,
		perturbation_range=A#agent.perturbation_range,
		opmode=OpMode
	},
	%io:format("S:~p~n",[{S,OpMode}]),
	loop(S,OpMode).

loop(S,gt)->
	Timeout = ?FIXED_STEPS * 2000 + 30000,
	receive
		{Cx_PId,evaluation_completed,Fitness,Cycles,Time,GoalReachedFlag}->

			%io:format("Fitness: ~p,Cycles: ~p,Time: ~p,GoalReachedFlag:~p~n",[Fitness,Cycles,Time,GoalReachedFlag]),
			%io:format("E Msg:~p~n E S:~p~n",[{Cx_PId,evaluation_completed,Fitness,Cycles,Time,GoalReachedFlag},S]),
			IdsNPIds = S#state.idsNpids,
			{U_HighestFitness,U_Attempt}=case Fitness > S#state.highest_fitness of
				true ->
					[NPId ! {self(),weight_backup} || NPId <- S#state.npids],
					case S#state.substrate_pid of
            					undefined -> ok;
            					SubPId ->
                					SubPId ! {self(), backup_substrate},
                					receive {SubPId, ready} -> ok end
        			end,
					{Fitness,0};
				false ->
					Perturbed_NIdPs=get(perturbed),
					[ets:lookup_element(IdsNPIds,NId,2) ! {self(),weight_restore} || {NId,_Spread} <- Perturbed_NIdPs],
					case S#state.substrate_pid of
            					undefined -> ok;
            					SubPId ->
                					SubPId ! {self(), revert_substrate},
                					receive {SubPId, ready} -> ok end
        			end,
					{S#state.highest_fitness,S#state.attempt+1}
			end,

			[PId ! {self(), reset_prep} || PId <- S#state.npids],
			gather_acks(length(S#state.npids)),
			[PId ! {self(), reset} || PId <- S#state.npids],

			U_CycleAcc = S#state.cycle_acc+Cycles,
			U_TimeAcc = S#state.time_acc+Time,
			U_EvalAcc = S#state.eval_acc+1,
			gen_server:cast(S#state.pm_pid,{self(),evaluations,S#state.specie_id,1,Cycles,Time}),

			case (U_Attempt >= S#state.max_attempts) or (GoalReachedFlag == true) of
				true ->	%End training
					A=genotype:dirty_read({agent,S#state.agent_id}),
					genotype:write(A#agent{fitness=U_HighestFitness}),
					backup_genotype(S#state.idsNpids,S#state.npids),
					terminate_phenotype(S#state.cx_pid,S#state.spids,S#state.npids,S#state.apids,S#state.scape_pids,S#state.cpp_pids,S#state.cep_pids,S#state.substrate_pid),
					io:format("Agent:~p terminating. Genotype has been backed up.~n Fitness:~p~n TotEvaluations:~p~n TotCycles:~p~n TimeAcc:~p~n",[self(),U_HighestFitness,U_EvalAcc,U_CycleAcc,U_TimeAcc]),
					case GoalReachedFlag of
						true ->
							gen_server:cast(S#state.pm_pid,{S#state.agent_id,goal_reached});
						_ ->
							ok
					end,
					gen_server:cast(S#state.pm_pid,{S#state.agent_id,terminated,U_HighestFitness});
				false -> %Continue training
					TuningSelectionFunction=S#state.tuning_selection_f,
					PerturbationRange = S#state.perturbation_range,
					AnnealingParameter = S#state.annealing_parameter,
					ChosenNIdPs=tuning_selection:TuningSelectionFunction(S#state.nids,S#state.generation,PerturbationRange,AnnealingParameter),
					[ets:lookup_element(IdsNPIds,NId,2) ! {self(),weight_perturb,Spread} || {NId,Spread} <- ChosenNIdPs],
					%io:format("ChosenNPIds:~p~n",[ChosenNIdPs]),
					put(perturbed,ChosenNIdPs),
					Cx_PId ! {self(),reactivate},
					U_S =S#state{
						cycle_acc=U_CycleAcc,
						time_acc=U_TimeAcc,
						eval_acc=U_EvalAcc,
						attempt=U_Attempt,
						highest_fitness=U_HighestFitness
					},
					exoself:loop(U_S,gt)
			end
		after Timeout  ->
			io:format("exoself:~p stuck.~n",[S#state.agent_id]),
			A = genotype:read({agent, S#state.agent_id}),
			genotype:write(A#agent{fitness = S#state.highest_fitness}),
			backup_genotype(S#state.idsNpids, S#state.npids),
			terminate_phenotype(S#state.cx_pid,S#state.spids,S#state.npids,S#state.apids,S#state.scape_pids,S#state.cpp_pids,S#state.cep_pids,S#state.substrate_pid),
			%[erlang:exit(Pid, kill) || {_Id, Pid} <- S#state.idsNpids],
					
			gen_server:cast(S#state.pm_pid, {S#state.agent_id, terminated, S#state.highest_fitness}),
			{stop, normal, S}
	end;
loop(S,benchmark)->
	receive
		{Cx_PId,evaluation_completed,Fitness,Cycles,Time,GoalReachedFlag}->
			terminate_phenotype(S#state.cx_pid,S#state.spids,S#state.npids,S#state.apids,S#state.scape_pids,S#state.cpp_pids,S#state.cep_pids,S#state.substrate_pid),
			io:format("Benchmark complete, agent:~p terminating. Fitness:~p~n TotCycles:~p~n TimeAcc:~p Goal:~p~n",[self(),Fitness,Cycles,Time,GoalReachedFlag]),
			S#state.pm_pid ! {self(),benchmark_complete,S#state.specie_id,Fitness,Cycles,Time}
	end;
loop(S,test)->
	receive
		{Cx_PId,evaluation_completed,Fitness,Cycles,Time,GoalReachedFlag}->
			terminate_phenotype(S#state.cx_pid,S#state.spids,S#state.npids,S#state.apids,S#state.scape_pids,S#state.cpp_pids,S#state.cep_pids,S#state.substrate_pid),
			io:format("Test complete, agent:~p terminating. Fitness:~p~n TotCycles:~p~n TimeAcc:~p Goal:~p~n",[self(),Fitness,Cycles,Time,GoalReachedFlag]),
			S#state.pm_pid ! {self(),benchmark_complete,S#state.specie_id,Fitness,Cycles,Time}
	end.

spawn_CerebralUnits(IdsNPIds,CerebralUnitType,[Id|Ids])-> 
	PId = CerebralUnitType:gen(self(),node()),
	ets:insert(IdsNPIds,{Id,PId}), 
	ets:insert(IdsNPIds,{PId,Id}), 
	spawn_CerebralUnits(IdsNPIds,CerebralUnitType,Ids); 
spawn_CerebralUnits(IdsNPIds,_CerebralUnitType,[])-> 
	ets:insert(IdsNPIds,{bias,bias}).

spawn_Scapes(IdsNPIds,Sensor_Ids,Actuator_Ids,Agent_Id)->
	Sensor_Scapes = [(genotype:dirty_read({sensor,Id}))#sensor.scape || Id<-Sensor_Ids], 
	Actuator_Scapes = [(genotype:dirty_read({actuator,Id}))#actuator.scape || Id<-Actuator_Ids], 
	Unique_Scapes = Sensor_Scapes++(Actuator_Scapes--Sensor_Scapes), 
	Private_SN_Tuples=[{scape:gen(self(),node()),ScapeName} || {private,ScapeName}<-Unique_Scapes],
	[ets:insert(IdsNPIds,{ScapeName,PId}) || {PId,ScapeName} <- Private_SN_Tuples], 
	[ets:insert(IdsNPIds,{PId,ScapeName}) || {PId,ScapeName} <-Private_SN_Tuples],
	[PId ! {self(),ScapeName} || {PId,ScapeName} <- Private_SN_Tuples],
	[PId || {PId,_ScapeName} <-Private_SN_Tuples].

enter_PublicScape(IdsNPIds,Sensor_Ids,Actuator_Ids,Agent_Id)->
	io:format("SIds:~p AIds:~p~n",[Sensor_Ids,Actuator_Ids]),
	A = genotype:dirty_read({agent,Agent_Id}),
	Sensors = [genotype:dirty_read({sensor,Id}) || Id<-Sensor_Ids],
	Actuators = [genotype:dirty_read({actuator,Id}) || Id<-Actuator_Ids],
	TotNeurons = length((genotype:dirty_read({cortex,A#agent.cx_id}))#cortex.neuron_ids),
	Morphology = (A#agent.constraint)#constraint.morphology,
	Sensor_Scapes = [Sensor#sensor.scape || Sensor<-Sensors], 
	Actuator_Scapes = [Actuator#actuator.scape || Actuator<-Actuators], 
	Unique_Scapes = Sensor_Scapes++(Actuator_Scapes--Sensor_Scapes),
	io:format("Unique_Scapes:~p~n",[Unique_Scapes]),
	Public_SN_Tuples=[{gen_server:call(polis,{get_scape,ScapeName}),ScapeName} || {public,ScapeName}<-Unique_Scapes],
	[gen_server:call(PId,{enter,Morphology,Agent_Id,Sensors,Actuators,TotNeurons}) || {PId,ScapeName} <- Public_SN_Tuples].
	
reenter_PublicScape([PS_PId|PS_PIds],Sensors,Actuators,Agent_Id,Morphology,TotNeurons)->
	gen_server:call(PS_PId,{enter,Morphology,Agent_Id,Sensors,Actuators,TotNeurons}),
	reenter_PublicScape(PS_PIds,Sensors,Actuators,Agent_Id,Morphology,TotNeurons);
reenter_PublicScape([],_Sensors,_Actuators,_Agent_Id,_Morphology,_TotNeurons)->
	ok.

link_Sensors([SId|Sensor_Ids],IdsNPIds,OpMode) ->
	S=genotype:dirty_read({sensor,SId}),
	SPId = ets:lookup_element(IdsNPIds,SId,2),
	Cx_PId = ets:lookup_element(IdsNPIds,S#sensor.cx_id,2),
	SName = S#sensor.name,
	Fanout_Ids = S#sensor.fanout_ids,
	Fanout_PIds = [ets:lookup_element(IdsNPIds,Id,2) || Id <- Fanout_Ids],
	Scape=case S#sensor.scape of
		{private,ScapeName}->
			ets:lookup_element(IdsNPIds,ScapeName,2)
	end,
	SPId ! {self(),{SId,Cx_PId,Scape,SName,S#sensor.vl,S#sensor.parameters,Fanout_PIds,OpMode}},
	link_Sensors(Sensor_Ids,IdsNPIds,OpMode);
link_Sensors([],_IdsNPIds,_OpMode)->
	ok.
link_Actuators([AId|Actuator_Ids],IdsNPIds,OpMode) ->
	A=genotype:dirty_read({actuator,AId}),
	APId = ets:lookup_element(IdsNPIds,AId,2),
	Cx_PId = ets:lookup_element(IdsNPIds,A#actuator.cx_id,2),
	AName = A#actuator.name,
	Fanin_Ids = A#actuator.fanin_ids,
	Fanin_PIds = [ets:lookup_element(IdsNPIds,Id,2) || Id <- Fanin_Ids],
	Scape=case A#actuator.scape of
		{private,ScapeName}->
			ets:lookup_element(IdsNPIds,ScapeName,2)
	end,
	APId ! {self(),{AId,Cx_PId,Scape,AName,A#actuator.parameters,Fanin_PIds,OpMode}},
	link_Actuators(Actuator_Ids,IdsNPIds,OpMode);
link_Actuators([],_IdsNPIds,_OpMode)->
	ok.
link_SubstrateCPPs([CPP_Id|CPP_Ids],IdsNPIds,Substrate_PId) ->
	CPP=genotype:dirty_read({sensor,CPP_Id}),
	CPP_PId = ets:lookup_element(IdsNPIds,CPP_Id,2),
	Cx_PId = ets:lookup_element(IdsNPIds,CPP#sensor.cx_id,2),
	CPPName = CPP#sensor.name,
	Fanout_Ids = CPP#sensor.fanout_ids,
	Fanout_PIds = [ets:lookup_element(IdsNPIds,Id,2) || Id <- Fanout_Ids],
	CPP_PId ! {self(),{CPP_Id,Cx_PId,Substrate_PId,CPPName,CPP#sensor.vl,CPP#sensor.parameters,Fanout_PIds}},
	link_SubstrateCPPs(CPP_Ids,IdsNPIds,Substrate_PId);
link_SubstrateCPPs([],_IdsNPIds,_Substrate_PId)->
	ok.
link_SubstrateCEPs([CEP_Id|CEP_Ids],IdsNPIds,Substrate_PId) ->
	CEP=genotype:dirty_read({actuator,CEP_Id}),
	CEP_PId = ets:lookup_element(IdsNPIds,CEP_Id,2),
	Cx_PId = ets:lookup_element(IdsNPIds,CEP#actuator.cx_id,2),
	CEPName = CEP#actuator.name,
	Fanin_Ids = CEP#actuator.fanin_ids,
	Fanin_PIds = [ets:lookup_element(IdsNPIds,Id,2) || Id <- Fanin_Ids],
	CEP_PId ! {self(),{CEP_Id,Cx_PId,Substrate_PId,CEPName,CEP#actuator.parameters,Fanin_PIds}},
	link_SubstrateCEPs(CEP_Ids,IdsNPIds,Substrate_PId);
link_SubstrateCEPs([],_IdsNPIds,_Substrate_PId)->
	ok.
link_Neurons([NId|Neuron_Ids],IdsNPIds,HeredityType) ->
	N=genotype:dirty_read({neuron,NId}),
	NPId = ets:lookup_element(IdsNPIds,NId,2),
	Cx_PId = ets:lookup_element(IdsNPIds,N#neuron.cx_id,2),
	AFName = N#neuron.af,
	PFName = N#neuron.pf,
	AggrFName = N#neuron.aggr_f,
	Input_IdPs = N#neuron.input_idps,
	Input_IdPs_Modulation = N#neuron.input_idps_modulation,
	Output_Ids = N#neuron.output_ids,
	RO_Ids = N#neuron.ro_ids,
	SI_PIdPs = convert_IdPs2PIdPs(IdsNPIds,Input_IdPs,[]),
	MI_PIdPs = convert_IdPs2PIdPs(IdsNPIds,Input_IdPs_Modulation,[]),
	O_PIds = [ets:lookup_element(IdsNPIds,Id,2) || Id <- Output_Ids],
	RO_PIds = [ets:lookup_element(IdsNPIds,Id,2) || Id <- RO_Ids],
	NPId ! {self(),{NId,Cx_PId,AFName,PFName,AggrFName,HeredityType,SI_PIdPs,MI_PIdPs,O_PIds,RO_PIds}},
	link_Neurons(Neuron_Ids,IdsNPIds,HeredityType);
link_Neurons([],_IdsNPIds,HeredityType)->
	ok.
convert_IdPs2PIdPs(IdsNPIds,[{Id,WeightsP}|Fanin_IdPs],Acc)->
	convert_IdPs2PIdPs(IdsNPIds,Fanin_IdPs,[{ets:lookup_element(IdsNPIds,Id,2),WeightsP}|Acc]);
convert_IdPs2PIdPs(_IdsNPIds,[],Acc)->
	lists:reverse(Acc).

link_Cortex(Cx,IdsNPIds) ->
	Cx_Id = Cx#cortex.id,
	Cx_PId = ets:lookup_element(IdsNPIds,Cx_Id,2),
	SIds = Cx#cortex.sensor_ids,
	AIds = Cx#cortex.actuator_ids,
	NIds = Cx#cortex.neuron_ids,
	SPIds = [ets:lookup_element(IdsNPIds,SId,2) || SId <- SIds],
	NPIds = [ets:lookup_element(IdsNPIds,NId,2) || NId <- NIds],
	APIds = [ets:lookup_element(IdsNPIds,AId,2) || AId <- AIds],
	Cx_PId ! {self(),Cx_Id,SPIds,NPIds,APIds},
	{SPIds,NPIds,APIds}.
backup_genotype(IdsNPIds,NPIds)->
	Neuron_IdsNWeights = get_backup(NPIds,[]),
	update_genotype(IdsNPIds,Neuron_IdsNWeights),
	io:format("Finished updating genotype~n").

get_backup([NPId|NPIds],Acc)->
	NPId ! {self(),get_backup},
	receive
		{NPId,NId,SWeightTuples,MWeightTuples}->
			get_backup(NPIds,[{NId,SWeightTuples,MWeightTuples}|Acc])
	end;
get_backup([],Acc)->
	Acc.

update_genotype(IdsNPIds,[{N_Id,SI_PIdPs,MI_PIdPs}|WeightPs])->
	N = genotype:dirty_read({neuron,N_Id}),
	Updated_SI_IdPs = convert_PIdPs2IdPs(IdsNPIds,SI_PIdPs,[]),
	Updated_MI_IdPs = convert_PIdPs2IdPs(IdsNPIds,MI_PIdPs,[]),
	U_N = N#neuron{input_idps = Updated_SI_IdPs,input_idps_modulation=Updated_MI_IdPs},
	genotype:write(U_N),
	%io:format("N:~p~n U_N:~p~n Genotype:~p~n U_Genotype:~p~n",[N,U_N,Genotype,U_Genotype]),
	update_genotype(IdsNPIds,WeightPs);
update_genotype(_IdsNPIds,[])->
	ok.
convert_PIdPs2IdPs(IdsNPIds,[{PId,WeightsP}|Input_PIdPs],Acc)->
	convert_PIdPs2IdPs(IdsNPIds,Input_PIdPs,[{ets:lookup_element(IdsNPIds,PId,2),WeightsP}|Acc]);
convert_PIdPs2IdPs(_IdsNPIds,[],Acc)->
	lists:reverse(Acc).
terminate_phenotype(Cx_PId,SPIds,NPIds,APIds,ScapePIds,CPP_PIds,CEP_PIds,Substrate_PId)->
	kill_pids(ScapePIds),
	case Substrate_PId == undefined of
		true ->
			ok;
		false ->
			kill_pid(Substrate_PId),
            		kill_pids(CPP_PIds),
            		kill_pids(CEP_PIds)
	end,
	kill_pids(APIds),
    kill_pids(SPIds),
    kill_pids(NPIds),
	kill_pid(Cx_PId),
    	ok.

kill_pids(undefined) -> ok;
kill_pids(PIds) when is_list(PIds) ->
    [kill_pid(PId) || PId <- PIds];
kill_pids(_) -> ok.

kill_pid(PId) when is_pid(PId) ->
    case erlang:is_process_alive(PId) of
        true ->
            erlang:exit(PId, kill);
        false ->
            ok
    end;
kill_pid(_) -> ok.
gather_acks(0)->
	done;	
gather_acks(PId_Index)->
	receive
		{_From,ready}->
			gather_acks(PId_Index-1)
		after 100000 ->
			io:format("******** Not all acks received:~p~n",[PId_Index])
	end.
