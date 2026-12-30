-module(genome_mutator).
-include("records.hrl").

-export([mutate/1, mutate_tuning_annealing/1, mutate_tuning_selection/1,mutate_tot_topological_mutations/1]).
-export([mutate_heredity_type/1, mutate_weights/1,mutate_af/1, mutate_pf/1, mutate_plasticity_parameters/1, mutate_aggrf/1]).
-export([add_bias/1, remove_bias/1, link_FromElementToElement/3, cutlink_FromElementToElement/3, add_cep/1, add_cpp/1]).
-export([add_outlink/1, add_inlink/1, cut_link/1, add_neuron/1, remove_neuron/1, outsplice/1, add_actuatorlink/1, add_sensorlink/1, add_actuator/1, add_sensor/1, mutate_substrate_densities/1]).
-define(DELTA_MULTIPLIER,math:pi()*2).
-define(SAT_LIMIT,math:pi()*2).
-define(SEARCH_PARAMTERS_MUTATION_PROBABILITY,0.1).
-define(ES_MUTATORS,[
	mutate_tuning_selection,
	mutate_tuning_duration,
	mutate_tuning_annealing,
	mutate_tot_topological_mutations,
	mutate_heredity_type,
	mutate_perturbation_range
]).
-define(ACTUATORS,morphology:get_Actuators(A#agent.morphology)).
-define(SENSORS,morphology:get_Sensors(A#agent.morphology)).


mutate(Agent_Id)->
    rand:seed(exsss),
    F = fun()->
        mutate_SearchParameters(Agent_Id),
        A = genotype:read({agent,Agent_Id}),
        
        %% ดึงจำนวน TotMutations แบบปลอดภัย
        TotMutations = try
            {TTM_Name, Parameter} = A#agent.tot_topological_mutations_f,
            tot_topological_mutations:TTM_Name(Parameter, Agent_Id)
        catch
            _:_ -> 1 %% Default ถ้าระบบคำนวณ TTM พัง
        end,

        %io:format("Applying ~p Neural mutations...~n", [TotMutations]),
        OldGeneration = A#agent.generation,
        NewGeneration = OldGeneration + 1,
        genotype:write(A#agent{generation = NewGeneration}),
        apply_Mutators(Agent_Id, max(1, TotMutations)), %% บังคับรันอย่างน้อย 1 ครั้ง
        genotype:update_fingerprint(Agent_Id)
    end,
    
    case mnesia:transaction(F) of
        {atomic, Res} -> 
            %io:format("******** MUTATION SUCCESSFUL for Agent_Id:~p (Gen Updated) ********~n~n", [Agent_Id]),
            Res;
        {aborted, Reason} ->
            io:format("******** MUTATE TRANSACTION ABORTED Reason:~p ********~n", [Reason]),
            {error, Reason}
    end.
mutate_SearchParameters(Agent_Id)->
	case rand:uniform() < ?SEARCH_PARAMTERS_MUTATION_PROBABILITY of
		true ->
			TotMutations = rand:uniform(length(?ES_MUTATORS)),
			%io:format("Applying ~p Search Parameter mutations...~n", [TotMutations]),
			apply_ESMutators(Agent_Id,TotMutations);
		false ->
			ok
	end.
apply_ESMutators(_Agent_Id,0)->
	done;
apply_ESMutators(Agent_Id, MutationIndex) ->
	ES_Mutators = ?ES_MUTATORS,
	ES_Mutator = lists:nth(rand:uniform(length(ES_Mutators)), ES_Mutators),
	%io:format("Evolutionary Strategy Mutation Operator:~p~n", [ES_Mutator]),
	try genome_mutator:ES_Mutator(Agent_Id) of
		_ -> apply_ESMutators(Agent_Id, MutationIndex - 1)
	catch
		_:_Error ->
			apply_ESMutators(Agent_Id, MutationIndex - 1)
	end.

apply_Mutators(_Agent_Id, MutationIndex) when MutationIndex =< 0 ->
    done;
apply_Mutators(Agent_Id, MutationIndex) ->
	apply_NeuralMutator(Agent_Id),
	apply_Mutators(Agent_Id, MutationIndex - 1).

apply_NeuralMutator(Agent_Id) ->
    case genotype:read({agent, Agent_Id}) of
        undefined -> ok;
        A ->
            MutatorsP = A#agent.mutation_operators,
            Mutator = select_random_MO(MutatorsP),
            io:format("Mutation Operator:~p~n", [Mutator]),
            try
                genome_mutator:Mutator(Agent_Id)
            catch
                Class:Reason:Stack ->
                    io:format("[MUTATOR ERROR] ~p -> ~p:~p~n~p~n", [Mutator, Class, Reason, Stack]),
                    ok
            end
    end.

select_random_MO(MutatorsP) ->
    TotSize = lists:sum([S || {_, S} <- MutatorsP]),
    Choice = rand:uniform(TotSize),
    do_select(MutatorsP, Choice).

do_select([{MO, _} | []], _Choice) -> 
    MO;
do_select([{MO, SliceSize} | _], Choice) when Choice =< SliceSize -> 
    MO;
do_select([{_, SliceSize} | Rest], Choice) -> 
    do_select(Rest, Choice - SliceSize);
do_select([], _) -> 
    mutate_weights.

mutate_tuning_selection(Agent_Id)->
	A = genotype:read({agent,Agent_Id}),
	case (A#agent.constraint)#constraint.tuning_selection_fs -- [A#agent.tuning_selection_f] of
		[] ->
			exit("********ERROR:mutate_tuning_selection/1:: Nothing to mutate, only a single function available.");
		Tuning_Selection_Functions->
			New_TSF = lists:nth(rand:uniform(length(Tuning_Selection_Functions)),Tuning_Selection_Functions),
			U_A = A#agent{tuning_selection_f = New_TSF},
			genotype:write(U_A)
	end.
mutate_tuning_annealing(Agent_Id)->
	A = genotype:read({agent,Agent_Id}),
	case (A#agent.constraint)#constraint.annealing_parameters -- [A#agent.annealing_parameter] of
		[] ->
			exit("********ERROR:mutate_tuning_annealing/1:: Nothing to mutate, only a single function available.");
		Tuning_Annealing_Parameters->
			New_TAP = lists:nth(rand:uniform(length(Tuning_Annealing_Parameters)),Tuning_Annealing_Parameters),
			U_A = A#agent{annealing_parameter = New_TAP},
			genotype:write(U_A)
	end.
mutate_tot_topological_mutations(Agent_Id) ->
	A = genotype:read({agent, Agent_Id}),
	case (A#agent.constraint)#constraint.tot_topological_mutations_fs -- [A#agent.tot_topological_mutations_f] of
		[] -> ok;
		TTM_Functions ->
			New_TMM = lists:nth(rand:uniform(length(TTM_Functions)), TTM_Functions),
			U_A = A#agent{tot_topological_mutations_f = New_TMM},
			genotype:write(U_A)
	end.
mutate_heredity_type(Agent_Id)->
	A = genotype:read({agent,Agent_Id}),
	case (A#agent.constraint)#constraint.heredity_types -- [A#agent.heredity_type] of
		[] ->
			exit("********ERROR:mutate_heredity_type/1:: Nothing to mutate, only a single function available.");
		Heredity_Type_Pool->
			New_HT = lists:nth(rand:uniform(length(Heredity_Type_Pool)),Heredity_Type_Pool),
			U_A = A#agent{heredity_type = New_HT},
			genotype:write(U_A)
	end.
mutate_weights(Agent_Id)->
	A = genotype:read({agent,Agent_Id}),
	Cx_Id = A#agent.cx_id,
	Cx = genotype:read({cortex,Cx_Id}),
	N_Ids = Cx#cortex.neuron_ids,

	N_Id = lists:nth(rand:uniform(length(N_Ids)),N_Ids),
	N = genotype:read({neuron,N_Id}),
	Input_IdPs = N#neuron.input_idps,
	U_Input_IdPs = perturb_IdPs(Input_IdPs),
	U_N = N#neuron{input_idps = U_Input_IdPs},
	EvoHist = A#agent.evo_hist,
	U_EvoHist = [{mutate_weights,N_Id}|EvoHist],
	U_A = A#agent{evo_hist = U_EvoHist},
	genotype:write(U_N),
	genotype:write(U_A).
perturb_IdPs(Input_IdPs)->
	Tot_WeightsP=lists:sum([length(WeightsP) || {_Input_Id,WeightsP}<-Input_IdPs]),
	MP = 1/math:sqrt(Tot_WeightsP),
	perturb_IdPs(MP,Input_IdPs,[]).
perturb_IdPs(MP,[{Input_Id,WeightsP}|Input_IdPs],Acc)->
	U_WeightsP = perturb_weightsP(MP,WeightsP,[]),
	perturb_IdPs(MP,Input_IdPs,[{Input_Id,U_WeightsP}|Acc]);
perturb_IdPs(_MP,[],Acc)->
	lists:reverse(Acc).
perturb_weightsP(MP,[{W,PL}|Weights],Acc)->
	U_W = case rand:uniform() < MP of
		true->
			sat((rand:uniform()-0.5)*?DELTA_MULTIPLIER+W,-?SAT_LIMIT,?SAT_LIMIT);
		false ->
			W
	end,
	perturb_weightsP(MP,Weights,[{U_W,PL}|Acc]);
perturb_weightsP(_MP,[],Acc)->
	lists:reverse(Acc).
sat(Val,Min,Max)->
	if
		Val < Min -> Min;
		Val > Max -> Max;
		true -> Val
	end.

add_bias(Agent_Id)->
	A = genotype:read({agent,Agent_Id}),
	Cx_Id = A#agent.cx_id,
	Cx = genotype:read({cortex,Cx_Id}),
	N_Ids = Cx#cortex.neuron_ids,
	N_Id = lists:nth(rand:uniform(length(N_Ids)),N_Ids),
	Generation = A#agent.generation,
	
	N = genotype:read({neuron,N_Id}),
	SI_IdPs = N#neuron.input_idps,
	MI_IdPs = N#neuron.input_idps_modulation,
	{PFName,_NLParameters} = N#neuron.pf,
	case {lists:keymember(bias,1,SI_IdPs), lists:keymember(bias,1,MI_IdPs), PFName == neuromodulation, rand:uniform(2)} of
		{_,false,true,2} ->
			U_MI_IdPs = lists:append(MI_IdPs,[{bias,[{rand:uniform()-0.5,plasticity:PFName(weight_parameters)}]}]),
			U_N = N#neuron{
				input_idps_modulation = U_MI_IdPs,
				generation = Generation},
			EvoHist = A#agent.evo_hist,
			U_EvoHist = [{{add_bias,m},N_Id}|EvoHist],
			U_A = A#agent{evo_hist=U_EvoHist},
			genotype:write(U_N),
			genotype:write(U_A);
		{true,_,_,_} ->
			exit("********ERROR:add_bias:: This Neuron already has a bias in input_idps.");
		{false,_,_,_} ->
			U_SI_IdPs = lists:append(SI_IdPs,[{bias,[{rand:uniform()-0.5,plasticity:PFName(weight_parameters)}]}]),
			U_N = N#neuron{
				input_idps = U_SI_IdPs,
				generation = Generation},
			EvoHist = A#agent.evo_hist,
			U_EvoHist = [{{add_bias,s},N_Id}|EvoHist],
			U_A = A#agent{evo_hist=U_EvoHist},
			genotype:write(U_N),
			genotype:write(U_A)
	end.
remove_bias(Agent_Id)->
	A = genotype:read({agent,Agent_Id}),
	Cx_Id = A#agent.cx_id,
	Cx = genotype:read({cortex,Cx_Id}),
	N_Ids = Cx#cortex.neuron_ids,
	N_Id = lists:nth(rand:uniform(length(N_Ids)),N_Ids),
	Generation = A#agent.generation,
	
	N = genotype:read({neuron,N_Id}),
	SI_IdPs = N#neuron.input_idps,
	MI_IdPs = N#neuron.input_idps_modulation,
	{PFName,_NLParameters} = N#neuron.pf,
	case {lists:keymember(bias,1,SI_IdPs), lists:keymember(bias,1,MI_IdPs), PFName == neuromodulation, rand:uniform(2)} of
		{_,true,true,2} ->%Remove modulatory bias
			U_MI_IdPs = lists:keydelete(bias,1,MI_IdPs),
			U_N = N#neuron{
				input_idps_modulation = U_MI_IdPs,
				generation = Generation},
			EvoHist = A#agent.evo_hist,
			U_EvoHist = [{{remove_bias,m},N_Id}|EvoHist],
			U_A = A#agent{evo_hist=U_EvoHist},
			genotype:write(U_N),
			genotype:write(U_A);
		{false,_,_,_} ->
			exit("********ERROR:remove_bias:: This Neuron does not have a bias in input_idps.");
		{true,_,_,_} ->%Remove synaptic bias
			U_SI_IdPs = lists:keydelete(bias,1,SI_IdPs),
			U_N = N#neuron{
				input_idps = U_SI_IdPs,
				generation = Generation},
			EvoHist = A#agent.evo_hist,
			U_EvoHist = [{{remove_bias,s},N_Id}|EvoHist],
			U_A = A#agent{evo_hist=U_EvoHist},
			genotype:write(U_N),
			genotype:write(U_A)
	end.
mutate_af(Agent_Id)->
	A = genotype:read({agent,Agent_Id}),
	Cx_Id = A#agent.cx_id,
	Cx = genotype:read({cortex,Cx_Id}),
	N_Ids = Cx#cortex.neuron_ids,
	N_Id = lists:nth(rand:uniform(length(N_Ids)),N_Ids),
	Generation = A#agent.generation,
	
	N = genotype:read({neuron,N_Id}),
	AF = N#neuron.af,
	case (A#agent.constraint)#constraint.neural_afs -- [AF] of
		[] ->
			exit("********ERROR:mutate_af:: There are no other activation functions to use.");
		Activation_Functions ->
			NewAF = lists:nth(rand:uniform(length(Activation_Functions)),Activation_Functions),
			U_N = N#neuron{af=NewAF,generation=Generation},
			EvoHist = A#agent.evo_hist,
			U_EvoHist = [{mutate_af,N_Id}|EvoHist],
			U_A = A#agent{evo_hist=U_EvoHist},
			genotype:write(U_N),
			genotype:write(U_A)
	end.
mutate_pf(Agent_Id)->
	A = genotype:read({agent,Agent_Id}),
	Cx_Id = A#agent.cx_id,
	Cx = genotype:read({cortex,Cx_Id}),
	N_Ids = Cx#cortex.neuron_ids,
	N_Id = lists:nth(rand:uniform(length(N_Ids)),N_Ids),
	Generation = A#agent.generation,
	
	N = genotype:read({neuron,N_Id}),
	{PFName,_NLParameters} = N#neuron.pf,
	case (A#agent.constraint)#constraint.neural_pfns -- [PFName] of
		[] ->
			exit("********ERROR:mutate_pf:: There are no other plasticity functions to use.");
		Other_PFNames ->
			New_PFName = lists:nth(rand:uniform(length(Other_PFNames)),Other_PFNames),
			New_NLParameters = plasticity:New_PFName(neural_parameters),
			NewPF = {New_PFName,New_NLParameters},
			InputIdPs = N#neuron.input_idps,
			U_InputIdPs = [{Input_IdP,plasticity:New_PFName(weight_parameters)} || {Input_IdP,_OldPL} <- InputIdPs],
			U_N = N#neuron{pf=NewPF,input_idps = U_InputIdPs, generation=Generation},
			EvoHist = A#agent.evo_hist,
			U_EvoHist = [{mutate_pf,N_Id}|EvoHist],
			U_A = A#agent{evo_hist=U_EvoHist},
			genotype:write(U_N),
			genotype:write(U_A)
	end.
mutate_plasticity_parameters(Agent_Id)->
	A = genotype:read({agent,Agent_Id}),
	Cx_Id = A#agent.cx_id,
	Cx = genotype:read({cortex,Cx_Id}),
	N_Ids = Cx#cortex.neuron_ids,
	N_Id = lists:nth(rand:uniform(length(N_Ids)),N_Ids),
	N = genotype:read({neuron,N_Id}),
	{PFName,_Parameters} = N#neuron.pf,
	U_N = plasticity:PFName({N_Id,mutate}),
	EvoHist = A#agent.evo_hist,
	U_EvoHist = [{mutate_plasticity_parameters,N_Id}|EvoHist],
	U_A = A#agent{evo_hist=U_EvoHist},
	genotype:write(U_N),
	genotype:write(U_A).
mutate_aggrf(Agent_Id)->
	A = genotype:read({agent,Agent_Id}),
	Cx_Id = A#agent.cx_id,
	Cx = genotype:read({cortex,Cx_Id}),
	N_Ids = Cx#cortex.neuron_ids,
	N_Id = lists:nth(rand:uniform(length(N_Ids)),N_Ids),
	Generation = A#agent.generation,
	
	N = genotype:read({neuron,N_Id}),
	AggrF = N#neuron.aggr_f,
	case (A#agent.constraint)#constraint.neural_aggr_fs -- [AggrF] of
		[] ->
			exit("********ERROR:mutate_aggrf:: There are no other aggregation functions to use.");
		Aggregation_Functions ->
			NewAggrF = lists:nth(rand:uniform(length(Aggregation_Functions)),Aggregation_Functions),
			U_N = N#neuron{aggr_f=NewAggrF,generation=Generation},
			EvoHist = A#agent.evo_hist,
			U_EvoHist = [{mutate_aggrf,N_Id}|EvoHist],
			U_A = A#agent{evo_hist=U_EvoHist},
			genotype:write(U_N),
			genotype:write(U_A)
	end.

link_FromElementToElement(Agent_Id,From_ElementId,To_ElementId)->
	case {From_ElementId,To_ElementId} of
		{{_FromSId,neuron},{_ToSId,neuron}} ->
			link_FromNeuronToNeuron(Agent_Id,From_ElementId,To_ElementId);
		{{_FromSId,sensor},{_ToSId,neuron}} ->
			link_FromSensorToNeuron(Agent_Id,From_ElementId,To_ElementId);
		{{_FromNId,neuron},{_ToAId,actuator}} ->
			link_FromNeuronToActuator(Agent_Id,From_ElementId,To_ElementId)
	end.
link_FromNeuronToNeuron(Agent_Id,From_NeuronId,To_NeuronId)->
	A = genotype:read({agent,Agent_Id}),
	Generation = A#agent.generation,
	FromN = genotype:read({neuron,From_NeuronId}),
	U_FromN = link_FromNeuron(FromN,To_NeuronId,Generation),
	genotype:write(U_FromN),
	ToN = genotype:read({neuron,To_NeuronId}),%We read it afterwards, in the case that it's the same Element. Thus we do not overwrite the earlier changes.
	FromOVL = 1,
	U_ToN = link_ToNeuron(From_NeuronId,FromOVL,ToN,Generation),
	genotype:write(U_ToN).
link_FromNeuron(FromN,ToId,Generation)->
	{{FromLI,_},_} = FromN#neuron.id,
	{{ToLI,_},_} = ToId,
	FromOutput_Ids = FromN#neuron.output_ids,
	FromRO_Ids = FromN#neuron.ro_ids,
	case lists:member(ToId, FromOutput_Ids) of
		true ->
			exit("******** ERROR:add_NeuronO[can not add O_Id to Neuron]: ~p already a member of ~p~n",[ToId,FromN#neuron.id]);
		false ->
			{U_FromOutput_Ids,U_FromRO_Ids} = case FromLI >= ToLI of
				true ->
					{[ToId|FromOutput_Ids],[ToId|FromRO_Ids]};
				false ->
					{[ToId|FromOutput_Ids],FromRO_Ids}
			end,
			FromN#neuron{
				output_ids = U_FromOutput_Ids,
				ro_ids = U_FromRO_Ids,
				generation = Generation
			}
	end.
link_ToNeuron(FromId,FromOVL,ToN,Generation)->%TODO: Only allows a single connection from a presynaptic element.
	ToSI_IdPs = ToN#neuron.input_idps,
	ToMI_IdPs = ToN#neuron.input_idps_modulation,
	{PFName,_NLParameters}=ToN#neuron.pf,
	case {lists:keymember(FromId,1,ToSI_IdPs),lists:keymember(FromId,1,ToMI_IdPs)} of
		{false,false} ->
			case {PFName == neuromodulation, rand:uniform(2)} of
				{true,2} ->
					U_ToMI_IdPs = [{FromId, genotype:create_NeuralWeightsP(PFName,FromOVL,[])}|ToMI_IdPs],
					ToN#neuron{
						input_idps_modulation = U_ToMI_IdPs,
						generation = Generation
					};
				_ ->
					U_ToSI_IdPs = [{FromId, genotype:create_NeuralWeightsP(PFName,FromOVL,[])}|ToSI_IdPs],
					ToN#neuron{
						input_idps = U_ToSI_IdPs,
						generation = Generation
					}
			end;
		_ ->
			exit("ERROR:add_NeuronI::[can not add I_Id]: ~p already connected to ~p~n",[FromId,ToN#neuron.id])
	end.
link_FromSensorToNeuron(Agent_Id,From_SensorId,To_NeuronId)->
	A = genotype:read({agent,Agent_Id}),
	Generation = A#agent.generation,
	FromS = genotype:read({sensor,From_SensorId}),
	U_FromS = link_FromSensor(FromS,To_NeuronId,Generation),
	genotype:write(U_FromS),
	ToN = genotype:read({neuron,To_NeuronId}),
	FromOVL = FromS#sensor.vl,
	U_ToN = link_ToNeuron(From_SensorId,FromOVL,ToN,Generation),
	genotype:write(U_ToN).
link_FromSensor(FromS,ToId,Generation)->
	FromFanout_Ids = FromS#sensor.fanout_ids,
	case lists:member(ToId, FromFanout_Ids) of
		true ->
			exit("******** ERROR:link_FromSensor[can not add ToId to Sensor]: ~p already a member of ~p~n",[ToId,FromS#sensor.id]);
		false ->
			FromS#sensor{
				fanout_ids = [ToId|FromFanout_Ids],
				generation=Generation
			}
	end.
link_FromNeuronToActuator(Agent_Id,From_NeuronId,To_ActuatorId)->
	A = genotype:read({agent,Agent_Id}),
	Generation = A#agent.generation,
	FromN = genotype:read({neuron,From_NeuronId}),
	U_FromN = link_FromNeuron(FromN,To_ActuatorId,Generation),
	genotype:write(U_FromN),
	ToA = genotype:read({actuator,To_ActuatorId}),
	Fanin_Ids = ToA#actuator.fanin_ids,
	case length(Fanin_Ids) >= ToA#actuator.vl of
		true ->
			exit("******** ERROR:link_FromNeuronToActuator:: Actuator already fully connected");
		false ->
			U_Fanin_Ids = [From_NeuronId|Fanin_Ids],
			genotype:write(ToA#actuator{
				fanin_ids = U_Fanin_Ids,
				generation=Generation})
	end.
cutlink_FromElementToElement(Agent_Id,From_ElementId,To_ElementId)->
	case {From_ElementId,To_ElementId} of
		{{_FromId,neuron},{_ToId,neuron}} ->
			cutlink_FromNeuronToNeuron(Agent_Id,From_ElementId,To_ElementId);
		{{_FromId,sensor},{_ToId,neuron}} ->
			cutlink_FromSensorToNeuron(Agent_Id,From_ElementId,To_ElementId);
		{{_FromId,neuron},{_ToId,actuator}} ->
			cutlink_FromNeuronToActuator(Agent_Id,From_ElementId,To_ElementId)
	end.
cutlink_FromNeuronToNeuron(Agent_Id,From_NeuronId,To_NeuronId)->
	A = genotype:read({agent,Agent_Id}),
	Generation = A#agent.generation,
	FromN = genotype:read({neuron,From_NeuronId}),
	U_FromN = cutlink_FromNeuron(FromN,To_NeuronId,Generation),
	genotype:write(U_FromN),
	ToN = genotype:read({neuron,To_NeuronId}),
	U_ToN = cutlink_ToNeuron(From_NeuronId,ToN,Generation),
	genotype:write(U_ToN).
cutlink_FromNeuron(FromN,ToId,Generation)->
	FromOutput_Ids = FromN#neuron.output_ids,
	FromRO_Ids = FromN#neuron.ro_ids,
	case lists:member(ToId, FromOutput_Ids) of
		true ->
			U_FromOutput_Ids = FromOutput_Ids--[ToId],
			U_FromRO_Ids = FromRO_Ids--[ToId],%Not necessary if not recursive...
			FromN#neuron{
				output_ids = U_FromOutput_Ids,
				ro_ids = U_FromRO_Ids,
				generation = Generation};
		false ->
			exit("ERROR:: cutlink_FromNeuron [can not remove O_Id]: ~p not a member of ~p~n",[ToId,FromN#neuron.id])
	end.
cutlink_ToNeuron(FromId,ToN,Generation)->
	ToSI_IdPs = ToN#neuron.input_idps,
	ToMI_IdPs = ToN#neuron.input_idps_modulation,
	Guard1 = lists:keymember(FromId, 1, ToSI_IdPs),
	Guard2 = lists:keymember(FromId, 1, ToMI_IdPs),
	if 
		Guard1->
			U_ToSI_IdPs = lists:keydelete(FromId,1,ToSI_IdPs),
			ToN#neuron{
				input_idps = U_ToSI_IdPs,
				generation = Generation};
		Guard2 ->
			U_ToMI_IdPs = lists:keydelete(FromId,1,ToMI_IdPs),
			ToN#neuron{
				input_idps = U_ToMI_IdPs,
				generation = Generation};
		true ->
			exit("ERROR[can not remove I_Id]: ~p not a member of ~p~n",[FromId,ToN#neuron.id])
	end.
cutlink_FromSensorToNeuron(Agent_Id,From_SensorId,To_NeuronId)->
	A = genotype:read({agent,Agent_Id}),
	Generation = A#agent.generation,
	FromS = genotype:read({sensor,From_SensorId}),
	U_FromS = cutlink_FromSensor(FromS,To_NeuronId,Generation),
	genotype:write(U_FromS),
	ToN = genotype:read({neuron,To_NeuronId}),
	U_ToN = cutlink_ToNeuron(From_SensorId,ToN,Generation),
	genotype:write(U_ToN).
cutlink_FromSensor(FromS,ToId,Generation)->
	FromFanout_Ids = FromS#sensor.fanout_ids,
	case lists:member(ToId, FromFanout_Ids) of
		true ->
			U_FromFanout_Ids = FromFanout_Ids--[ToId],
			FromS#sensor{
				fanout_ids = U_FromFanout_Ids,
				generation=Generation};
		false ->
			exit("ERROR:: cutlink_FromSensor [can not remove ToId]: ~p not a member of ~p~n",[ToId,FromS#sensor.id])
	end.
cutlink_FromNeuronToActuator(Agent_Id,From_NeuronId,To_ActuatorId)->
	A = genotype:read({agent,Agent_Id}),
	Generation = A#agent.generation,
	FromN = genotype:read({neuron,From_NeuronId}),
	U_FromN = cutlink_FromNeuron(FromN,To_ActuatorId,Generation),
	genotype:write(U_FromN),
	ToA = genotype:read({actuator,To_ActuatorId}),
	U_ToA = cutlink_ToActuator(From_NeuronId,ToA,Generation),
	genotype:write(U_ToA).
cutlink_ToActuator(FromId,ToA,Generation)->
	ToFanin_Ids = ToA#actuator.fanin_ids,
	case lists:member(FromId, ToFanin_Ids) of
		true ->
			U_ToFanin_Ids = ToFanin_Ids--[FromId],
			ToA#actuator{
				fanin_ids = U_ToFanin_Ids,
				generation=Generation};
		false ->
			exit("ERROR:: cutlink_ToActuator [can not remove FromId]: ~p not a member of ~p~n",[FromId,ToA])
	end.
add_outlink(Agent_Id)->
	A = genotype:read({agent,Agent_Id}),
	Cx_Id = A#agent.cx_id,
	Cx = genotype:read({cortex,Cx_Id}),
	N_Ids = Cx#cortex.neuron_ids,
	N_Id = lists:nth(rand:uniform(length(N_Ids)),N_Ids),
	N = genotype:read({neuron,N_Id}),
	Output_Ids = N#neuron.output_ids,
	Outlink_NIdPool = filter_OutlinkIdPool(A#agent.constraint,N_Id,N_Ids),
	case Outlink_NIdPool -- Output_Ids of
		[] ->
			exit("********ERROR:add_outlink:: Neuron already connected to all ids");
		Available_Ids ->
			To_Id = lists:nth(rand:uniform(length(Available_Ids)),Available_Ids),
			link_FromElementToElement(Agent_Id,N_Id,To_Id),
			EvoHist = A#agent.evo_hist,
			U_EvoHist = [{add_outlink,N_Id,To_Id}|EvoHist],
			U_A = A#agent{evo_hist=U_EvoHist},
			genotype:write(U_A)
	end.
filter_OutlinkIdPool(C,N_Id,N_Ids)->
	case C#constraint.connection_architecture of
		recurrent ->
			N_Ids;
		feedforward ->
			{{LI,_},neuron} = N_Id,
			[{{Outlink_LI,Outlink_UniqueId},neuron} || {{Outlink_LI,Outlink_UniqueId},neuron} <- N_Ids, Outlink_LI > LI]
	end.
add_inlink(Agent_Id)->
	A = genotype:read({agent,Agent_Id}),
	Cx_Id = A#agent.cx_id,
	Cx = genotype:read({cortex,Cx_Id}),
	N_Ids = Cx#cortex.neuron_ids,
	S_Ids = case A#agent.encoding_type of
		neural ->
			Cx#cortex.sensor_ids;
		substrate ->
			Substrate_Id=A#agent.substrate_id,
			Substrate=genotype:read({substrate,Substrate_Id}),
			Substrate#substrate.cpp_ids
	end,
	N_Id = lists:nth(rand:uniform(length(N_Ids)),N_Ids),
	N = genotype:read({neuron,N_Id}),
	{I_Ids,_WeightPLists} = lists:unzip(N#neuron.input_idps),
	Inlink_NIdPool = filter_InlinkIdPool(A#agent.constraint,N_Id,N_Ids),
	case lists:append(S_Ids,Inlink_NIdPool) -- I_Ids of
		[] ->
			exit("********ERROR:add_INLink:: Neuron already connected from all ids");
		Available_Ids ->
			From_Id = lists:nth(rand:uniform(length(Available_Ids)),Available_Ids),
			link_FromElementToElement(Agent_Id,From_Id,N_Id),
			EvoHist = A#agent.evo_hist,
			U_EvoHist = [{add_inlink,From_Id,N_Id}|EvoHist],
			genotype:write(A#agent{evo_hist=U_EvoHist})
	end.
filter_InlinkIdPool(C,N_Id,N_Ids)->
	case C#constraint.connection_architecture of
		recurrent ->
			N_Ids;
		feedforward ->
			{{LI,_},neuron} = N_Id,
			[{{Inlink_LI,Inlink_UniqueId},neuron} || {{Inlink_LI,Inlink_UniqueId},neuron} <- N_Ids, Inlink_LI < LI]
	end.
add_neuron(Agent_Id)->%Adds neuron and connects it to other neurons, not sensors or actuators.
	A = genotype:read({agent,Agent_Id}),
	Generation = A#agent.generation,
	Pattern = A#agent.pattern,
	Cx_Id = A#agent.cx_id,
	Cx = genotype:read({cortex,Cx_Id}),

	if 
        length(Cx#cortex.neuron_ids) > 40 -> 
            %io:format("Max Neurons reached, skipping add_neuron~n"),
            ok;
        true ->
            N_Ids = Cx#cortex.neuron_ids,
	S_Ids = case A#agent.encoding_type of
		neural ->
			Cx#cortex.sensor_ids;
		substrate ->
			Substrate_Id=A#agent.substrate_id,
			Substrate=genotype:read({substrate,Substrate_Id}),
			Substrate#substrate.cpp_ids
	end,
	{TargetLayer,TargetNeuron_Ids} = lists:nth(rand:uniform(length(Pattern)),Pattern),
	NewN_Id = {{TargetLayer,genotype:generate_UniqueId()},neuron},
	U_N_Ids = [NewN_Id|N_Ids],
	U_Pattern = lists:keyreplace(TargetLayer, 1, Pattern, {TargetLayer,[NewN_Id|TargetNeuron_Ids]}),
	SpecCon = A#agent.constraint,
	genotype:construct_Neuron(Cx_Id,Generation,SpecCon,NewN_Id,[],[]),
	Inlink_NIdPool = filter_InlinkIdPool(A#agent.constraint,NewN_Id,N_Ids),
	Outlink_NIdPool = filter_OutlinkIdPool(A#agent.constraint,NewN_Id,N_Ids),
	FromElementId_Pool = Inlink_NIdPool++S_Ids,
	ToElementId_Pool = Outlink_NIdPool,
	%io:format("ADD_NEURON From=~p To=~p N_Ids=~p~n",[length(FromElementId_Pool),length(ToElementId_Pool),length(N_Ids)]),
	case (FromElementId_Pool == []) or (ToElementId_Pool == []) of
		true ->
			%io:format("ADD_NEURON FAILED!~n"),
			ok;
			%exit("********ERROR::add_neuron(Agent_Id)::Can't add new neuron here, Inlink_NIdPool or Outlink_NIdPool is empty.");
		false ->
			%io:format("ADD_NEURON SUCCESS~n"),
			From_ElementId = lists:nth(rand:uniform(length(FromElementId_Pool)),FromElementId_Pool),
			To_ElementId = lists:nth(rand:uniform(length(ToElementId_Pool)),ToElementId_Pool),
			link_FromElementToElement(Agent_Id,From_ElementId,NewN_Id),
			link_FromElementToElement(Agent_Id,NewN_Id,To_ElementId),
			U_EvoHist = [{add_neuron,From_ElementId,NewN_Id,To_ElementId}|A#agent.evo_hist],
			genotype:write(Cx#cortex{neuron_ids = U_N_Ids}),
			genotype:write(A#agent{pattern=U_Pattern,evo_hist=U_EvoHist})
		end
    end.
outsplice(Agent_Id) ->
    A = genotype:read({agent, Agent_Id}),
    Generation = A#agent.generation,
    Pattern = A#agent.pattern,
    Cx_Id = A#agent.cx_id,
    Cx = genotype:read({cortex, Cx_Id}),
    N_Ids = Cx#cortex.neuron_ids,
    N_Id = lists:nth(rand:uniform(length(N_Ids)), N_Ids),
    N = genotype:read({neuron, N_Id}),
    {{LayerIndex, _UId}, neuron} = N_Id,
    Neuron_OIds = [Id || Id = {_, neuron} <- N#neuron.output_ids],
    case Neuron_OIds of
        [] ->
            ok;
        _ ->
            O_Id = lists:nth(rand:uniform(length(Neuron_OIds)), Neuron_OIds),
            {{OutputLayerIndex, _Output_UId}, _OutputType} = O_Id,
            %% Create a new Layer, or select an existing one between N_Id and the O_Id, and create the new unlinked neuron.
            NewLI = case OutputLayerIndex >= LayerIndex of
                true ->
                    get_NewLI(LayerIndex, OutputLayerIndex, next, Pattern);
                false ->
                    get_NewLI(LayerIndex, OutputLayerIndex, prev, Pattern)
            end,
            NewN_Id = {{NewLI, genotype:generate_UniqueId()}, neuron},
            SpecCon = A#agent.constraint,
            genotype:construct_Neuron(Cx_Id, Generation, SpecCon, NewN_Id, [], []),
            %% Update pattern.
            U_Pattern = case lists:keymember(NewLI, 1, Pattern) of
                true ->
                    {NewLI, InLayerIds} = lists:keyfind(NewLI, 1, Pattern),
                    lists:keyreplace(NewLI, 1, Pattern, {NewLI, [NewN_Id | InLayerIds]});
                false ->
                    lists:sort([{NewLI, [NewN_Id]} | Pattern])
            end,
            %% Disconnect the N_Id from the O_Id, and reconnect through NewN_Id
            cutlink_FromElementToElement(Agent_Id, N_Id, O_Id),
            link_FromElementToElement(Agent_Id, N_Id, NewN_Id),
            link_FromElementToElement(Agent_Id, NewN_Id, O_Id),
            %% Updated agent
            EvoHist = A#agent.evo_hist,
            U_EvoHist = [{outsplice, N_Id, NewN_Id, O_Id} | EvoHist],
            U_Cx = Cx#cortex{neuron_ids = [NewN_Id | Cx#cortex.neuron_ids]},
            genotype:write(U_Cx),
            genotype:write(A#agent{pattern = U_Pattern, evo_hist = U_EvoHist})
    end.
get_NewLI(LI,LI,_Direction,_Pattern)->
	LI;
get_NewLI(FromLI,ToLI,Direction,Pattern)->
	NewLI = case Direction of
		next ->
			get_NextLI(Pattern,FromLI,ToLI);
		prev ->
			get_PrevLI(lists:reverse(Pattern),FromLI,ToLI)
	end,
	NewLI.
get_NextLI([{FromLI,_LastLayerNIds}],FromLI,ToLI)->
	(FromLI+ToLI)/2;
get_NextLI([{LI,_LayerNIds}|Pattern],FromLI,ToLI)->
	case LI == FromLI of
		true ->
			[{NextLI,_NextLayerNIds}|_] = Pattern,
			case NextLI == ToLI of
				true ->
					(FromLI + ToLI)/2;
				false ->
					NextLI
			end;
		false ->
			get_NextLI(Pattern,FromLI,ToLI)
	end.
get_PrevLI([{FromLI,_FirstLayerNIds}],FromLI,ToLI)->
	(FromLI+ToLI)/2;
get_PrevLI([{LI,_LayerNIds}|Pattern],FromLI,ToLI)->
	case LI == FromLI of
		true ->
			[{PrevLI,_PrevLayerNIds}|_] = Pattern,
			case PrevLI == ToLI of
				true ->
					(FromLI + ToLI)/2;
				false ->
					PrevLI
			end;
		false ->
			get_PrevLI(Pattern,FromLI,ToLI)
	end.
add_sensorlink(Agent_Id)->
	A = genotype:read({agent,Agent_Id}),
	Cx_Id = A#agent.cx_id,
	Cx = genotype:read({cortex,Cx_Id}),
	N_Ids = Cx#cortex.neuron_ids,
	S_Ids = case A#agent.encoding_type of
		neural ->
			Cx#cortex.sensor_ids;
		substrate ->
			Substrate_Id=A#agent.substrate_id,
			Substrate=genotype:read({substrate,Substrate_Id}),
			Substrate#substrate.cpp_ids
	end,
	S_Id = lists:nth(rand:uniform(length(S_Ids)),S_Ids),
	S = genotype:read({sensor,S_Id}),
	case N_Ids -- S#sensor.fanout_ids of
		[] ->
			exit("********ERROR:add_sensorlink:: Sensor already connected to all N_Ids");
		Available_Ids ->
			N_Id = lists:nth(rand:uniform(length(Available_Ids)),Available_Ids),
			link_FromElementToElement(Agent_Id,S_Id,N_Id),
			EvoHist = A#agent.evo_hist,
			U_EvoHist = [{add_sensorlink,S_Id,N_Id}|EvoHist],
			genotype:write(A#agent{evo_hist=U_EvoHist})
	end.
add_actuatorlink(Agent_Id)->%TODO: There should be a preference towards non fully connected actuators.
	Agent = genotype:read({agent,Agent_Id}),
	Cx_Id = Agent#agent.cx_id,
	Cx = genotype:read({cortex,Cx_Id}),
	N_Ids = Cx#cortex.neuron_ids,
	A_Ids = case Agent#agent.encoding_type of
		neural ->
			Cx#cortex.actuator_ids;
		substrate ->
			Substrate_Id=Agent#agent.substrate_id,
			Substrate=genotype:read({substrate,Substrate_Id}),
			Substrate#substrate.cep_ids
	end,
	A_Id = lists:nth(rand:uniform(length(A_Ids)),A_Ids),
	A = genotype:read({actuator,A_Id}),
	case N_Ids -- A#actuator.fanin_ids of
		[] ->
			exit("********ERROR:add_actuatorlink:: Actuator already connected from all N_Ids");
		Available_Ids ->
			N_Id = lists:nth(rand:uniform(length(Available_Ids)),Available_Ids),
			link_FromElementToElement(Agent_Id,N_Id,A_Id),
			EvoHist = Agent#agent.evo_hist,
			U_EvoHist = [{add_actuatorlink,N_Id,A_Id}|EvoHist],
			genotype:write(Agent#agent{evo_hist=U_EvoHist})
	end.
add_sensor(Agent_Id)->%TODO: There should be a preference towards adding sensors not yet used.
	Agent = genotype:read({agent,Agent_Id}),
	Cx_Id = Agent#agent.cx_id,
	Cx = genotype:read({cortex,Cx_Id}),
	S_Ids = Cx#cortex.sensor_ids,
	SpeCon = Agent#agent.constraint,
	Morphology = SpeCon#constraint.morphology,
	case morphology:get_Sensors(Morphology)--[(genotype:read({sensor,S_Id}))#sensor{id=undefined,cx_id=undefined,fanout_ids=[],generation=undefined} || S_Id<-S_Ids] of
		[] ->
			exit("********ERROR:add_sensor(Agent_Id):: NN system is already using all available sensors");
		Available_Sensors ->
			NewS_Id = {{-1,genotype:generate_UniqueId()},sensor},
			NewSensor=(lists:nth(rand:uniform(length(Available_Sensors)),Available_Sensors))#sensor{id=NewS_Id,cx_id=Cx_Id},
			EvoHist = Agent#agent.evo_hist,
			case Agent#agent.encoding_type of
				neural->
					genotype:write(NewSensor),
					N_Ids = Cx#cortex.neuron_ids,
					N_Id = lists:nth(rand:uniform(length(N_Ids)),N_Ids),
					link_FromElementToElement(Agent_Id,NewS_Id,N_Id),
					U_EvoHist = [{add_sensor,NewS_Id,N_Id}|EvoHist];
				substrate ->
					Substrate_Id = Agent#agent.substrate_id,
					genotype:write(NewSensor#sensor{fanout_ids=[Substrate_Id]}),
					U_EvoHist = [{add_sensor,NewS_Id,Substrate_Id}|EvoHist]
			end,
			U_Cx = Cx#cortex{sensor_ids=[NewS_Id|S_Ids]},
			genotype:write(U_Cx),
			genotype:write(Agent#agent{evo_hist=U_EvoHist})
	end.
add_actuator(Agent_Id)->%TODO: There should be a preference towards adding actuators not yet used.
	Agent = genotype:read({agent,Agent_Id}),
	Cx_Id = Agent#agent.cx_id,
	Cx = genotype:read({cortex,Cx_Id}),
	A_Ids = Cx#cortex.actuator_ids,%TODO: Should we fill in all the fanin_ids locations, or just 1? and let evolution fill the rest?
	SpeCon = Agent#agent.constraint,
	Morphology = SpeCon#constraint.morphology,
	case morphology:get_Actuators(Morphology)--[(genotype:read({actuator,A_Id}))#actuator{cx_id=undefined,id=undefined,fanin_ids=[],generation=undefined} || A_Id<-A_Ids] of
		[] ->
			exit("********ERROR:add_actuator(Agent_Id):: NN system is already using all available actuators");
		Available_Actuators ->
			NewA_Id = {{1,genotype:generate_UniqueId()},actuator},
			NewActuator=(lists:nth(rand:uniform(length(Available_Actuators)),Available_Actuators))#actuator{id=NewA_Id,cx_id=Cx_Id},
			EvoHist = Agent#agent.evo_hist,
			case Agent#agent.encoding_type of
				neural ->
					genotype:write(NewActuator),
					N_Ids = Cx#cortex.neuron_ids,
					N_Id = lists:nth(rand:uniform(length(N_Ids)),N_Ids),
					link_FromElementToElement(Agent_Id,N_Id,NewA_Id),
					U_EvoHist = [{add_actuator,N_Id,NewA_Id}|EvoHist];
				substrate ->
					Substrate_Id = Agent#agent.substrate_id,
					genotype:write(NewActuator#actuator{fanin_ids=[Substrate_Id]}),
					U_EvoHist = [{add_actuator,Substrate_Id,NewA_Id}|EvoHist]
			end,
			U_Cx = Cx#cortex{actuator_ids=[NewA_Id|A_Ids]},
			genotype:write(U_Cx),
			genotype:write(Agent#agent{evo_hist=U_EvoHist})
	end.
add_cpp(Agent_Id)->%TODO: There should be a preference towards adding substrate_cpps not yet used.
	Agent = genotype:read({agent,Agent_Id}),
	case Agent#agent.encoding_type of
		neural->
			exit("********ERROR:add_cpp(Agent_Id):: NN is neural encoded, can not apply mutation operator.");
		substrate->
			Cx_Id = Agent#agent.cx_id,
			Cx = genotype:read({cortex,Cx_Id}),
			Substrate_Id = Agent#agent.substrate_id,
			Substrate=genotype:read({substrate,Substrate_Id}),
			Dimensions = length(Substrate#substrate.densities),
			Plasticity = Substrate#substrate.plasticity,
			CPP_Ids = Substrate#substrate.cpp_ids,
			case morphology:get_SubstrateCPPs(Dimensions,Plasticity)--[(genotype:read({sensor,CPP_Id}))#sensor{id=undefined,cx_id=undefined,fanout_ids=[],generation=undefined} || CPP_Id<-CPP_Ids] of
				[] ->
					exit("********ERROR:add_cpp(Agent_Id):: NN system is already using all available substrate_cpps");
				Available_CPPs ->
					NewCPP_Id = {{-1,genotype:generate_UniqueId()},sensor},
					NewCPP=(lists:nth(rand:uniform(length(Available_CPPs)),Available_CPPs))#sensor{id=NewCPP_Id,cx_id=Cx_Id},
					EvoHist = Agent#agent.evo_hist,
					genotype:write(NewCPP),
					N_Ids = Cx#cortex.neuron_ids,
					N_Id = lists:nth(rand:uniform(length(N_Ids)),N_Ids),
					link_FromElementToElement(Agent_Id,NewCPP_Id,N_Id),
					U_EvoHist = [{add_cpp,NewCPP_Id,N_Id}|EvoHist],
					U_Substrate = Substrate#substrate{cpp_ids=[NewCPP_Id|CPP_Ids]},
					genotype:write(U_Substrate),
					genotype:write(Agent#agent{evo_hist=U_EvoHist})
			end
	end.
add_cep(Agent_Id)->
	Agent = genotype:read({agent,Agent_Id}),
	case Agent#agent.encoding_type of
		neural->
			exit("********ERROR:add_cep(Agent_Id):: NN is neural encoded, can not apply mutation operator.");
		substrate->
			Cx_Id = Agent#agent.cx_id,
			Cx = genotype:read({cortex,Cx_Id}),
			Substrate_Id = Agent#agent.substrate_id,
			Substrate=genotype:read({substrate,Substrate_Id}),
			Dimensions = length(Substrate#substrate.densities),
			Plasticity = Substrate#substrate.plasticity,
			CEP_Ids = Substrate#substrate.cep_ids,
			case morphology:get_SubstrateCEPs(Dimensions,Plasticity)--[(genotype:read({actuator,CEP_Id}))#actuator{id=undefined,cx_id=undefined,fanin_ids=[],generation=undefined} || CEP_Id<-CEP_Ids] of
				[] ->
					exit("********ERROR:add_cep(Agent_Id):: NN system is already using all available substrate_cpps");
				Available_CEPs ->
					NewCEP_Id = {{-1,genotype:generate_UniqueId()},actuator},
					NewCEP=(lists:nth(rand:uniform(length(Available_CEPs)),Available_CEPs))#actuator{id=NewCEP_Id,cx_id=Cx_Id},
					EvoHist = Agent#agent.evo_hist,
					genotype:write(NewCEP),
					N_Ids = Cx#cortex.neuron_ids,
					N_Id = lists:nth(rand:uniform(length(N_Ids)),N_Ids),
					link_FromElementToElement(Agent_Id,N_Id,NewCEP_Id),
					U_EvoHist = [{add_cep,NewCEP_Id,N_Id}|EvoHist],
					U_Substrate = Substrate#substrate{cep_ids=[NewCEP_Id|CEP_Ids]},
					genotype:write(U_Substrate),
					genotype:write(Agent#agent{evo_hist=U_EvoHist})
			end
	end.
%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
%%%
remove_neuron(Agent_Id) ->
    A = genotype:read({agent, Agent_Id}),
    Generation = A#agent.generation,
    Pattern = A#agent.pattern,
    Cx_Id = A#agent.cx_id,
    Cx = genotype:read({cortex, Cx_Id}),
    N_Ids = Cx#cortex.neuron_ids,
    Removable_NIds = [N_Id || N_Id = {{LayerIndex, _UId}, neuron} <- N_Ids, LayerIndex /= 0],

    case (length(N_Ids) =< 30) or (Removable_NIds == []) of
        true -> ok;
        false ->
            Target_NId = lists:nth(rand:uniform(length(Removable_NIds)), Removable_NIds),
            Target_N = genotype:read({neuron, Target_NId}),
            {{TargetLayer, _UId}, neuron} = Target_NId,

            SI_Ids = [Input_Id || {Input_Id, _WeightsP} <- Target_N#neuron.input_idps],
            MI_Ids = [Input_Id || {Input_Id, _WeightsP} <- Target_N#neuron.input_idps_modulation],
            AllInput_Ids = lists:usort(SI_Ids ++ MI_Ids),
            lists:foreach(fun(From_Id) ->
                cutlink_FromElementToElement(Agent_Id, From_Id, Target_NId)
            end, AllInput_Ids),

            Output_Ids = Target_N#neuron.output_ids,
            lists:foreach(fun(To_Id) ->
                cutlink_FromElementToElement(Agent_Id, Target_NId, To_Id)
            end, Output_Ids),

            genotype:delete({neuron, Target_NId}),

            U_Pattern = case lists:keyfind(TargetLayer, 1, Pattern) of
                {TargetLayer, LayerN_Ids} ->
                    case LayerN_Ids -- [Target_NId] of
                        [] -> lists:keydelete(TargetLayer, 1, Pattern);
                        RemainingInLayer -> lists:keyreplace(TargetLayer, 1, Pattern, {TargetLayer, RemainingInLayer})
                    end;
                false -> Pattern
            end,

            U_N_Ids = N_Ids -- [Target_NId],
            U_Cx = Cx#cortex{neuron_ids = U_N_Ids},
            EvoHist = A#agent.evo_hist,
            U_EvoHist = [{remove_neuron, Target_NId} | EvoHist],
            
            genotype:write(U_Cx),
            genotype:write(A#agent{pattern = U_Pattern, evo_hist = U_EvoHist, generation = Generation})
    end.

cut_link(Agent_Id) ->
    A = genotype:read({agent, Agent_Id}),
    Cx_Id = A#agent.cx_id,
    Cx = genotype:read({cortex, Cx_Id}),
    N_Ids = Cx#cortex.neuron_ids,
    N_Id = lists:nth(rand:uniform(length(N_Ids)), N_Ids),
    N = genotype:read({neuron, N_Id}),
    SI_Ids = [From_Id || {From_Id, _} <- N#neuron.input_idps],
    case SI_Ids of
        [] -> ok;
        _ ->
            From_Id = lists:nth(rand:uniform(length(SI_Ids)), SI_Ids),
            cutlink_FromElementToElement(Agent_Id, From_Id, N_Id),
            U_EvoHist = [{cut_link, From_Id, N_Id} | A#agent.evo_hist],
            genotype:write(A#agent{evo_hist = U_EvoHist})
    end.
    
mutate_perturbation_range(Agent_Id) ->
    A = genotype:read({agent, Agent_Id}),
    CurrentRange = A#agent.perturbation_range,
    Factor = case rand:uniform(2) of 1 -> 1.2; 2 -> 0.8 end,
    NewRange = sat(CurrentRange * Factor, 0.01, 2.0),
    genotype:write(A#agent{perturbation_range = NewRange, evo_hist = [{mutate_perturbation_range, NewRange} | A#agent.evo_hist]}).
    
    
mutate_substrate_densities(Agent_Id) ->
    Agent = genotype:read({agent, Agent_Id}),
    case Agent#agent.encoding_type of
        neural -> ok;
        substrate ->
            Cx_Id = Agent#agent.cx_id,
            Cx = genotype:read({cortex, Cx_Id}),
            TotNeurons = length(Cx#cortex.neuron_ids),

            MaxAllowedDensity = sat(round(TotNeurons / 4), 7, 15),

            Substrate_Id = Agent#agent.substrate_id,
            Substrate = genotype:read({substrate, Substrate_Id}),
            CurrentDensities = Substrate#substrate.densities,
            
            %% ดึงเฉพาะชั้นตรงกลาง (ตัดหัว-ท้ายทิ้ง) มา Mutate แล้วครอบหัว-ท้ายด้วย 1
            NewDensities = case length(CurrentDensities) > 2 of
                true ->
                    HiddenLayers = lists:sublist(CurrentDensities, 2, length(CurrentDensities) - 2),
                    MutatedHidden = [
                        begin
                            Delta = rand:uniform(5) - 3,
                            sat(D + Delta, 5, MaxAllowedDensity)
                        end || D <- HiddenLayers
                    ],
                    [1 | MutatedHidden] ++ [1];
                false ->
                    CurrentDensities
            end,
            
            case NewDensities == CurrentDensities of
                true -> ok;
                false ->
                    U_Substrate = Substrate#substrate{densities = NewDensities},
                    genotype:write(U_Substrate),
                    genotype:write(Agent#agent{evo_hist = [{mutate_substrate_densities, NewDensities} | Agent#agent.evo_hist]})
            end
    end.
