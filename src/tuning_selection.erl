-module(tuning_selection).
-include("records.hrl").
-export([dynamic_random/4]).

dynamic_random(N_Ids,AgentGeneration,PerturbationRange,AnnealingParameter) ->
	ChosenN_IdPs = case extract_CurGenNIdPs(N_Ids,AgentGeneration,math:sqrt(1/rand:uniform()),PerturbationRange,AnnealingParameter,[]) of
		[] ->
			[N_Id|_] = N_Ids,
			[{N_Id,PerturbationRange*math:pi()}];
		ExtractedN_IdPs->
			ExtractedN_IdPs
	end,
	Tot_Neurons = length(ChosenN_IdPs),
	MutationP = 1/math:sqrt(Tot_Neurons),
	choose_randomNIdPs(MutationP,ChosenN_IdPs).
extract_CurGenNIdPs([N_Id|N_Ids],Generation,AgeLimit,PR,AP,Acc)->
	N = genotype:dirty_read({neuron,N_Id}),
	NeuronGen = N#neuron.generation,
	case NeuronGen >= (Generation-AgeLimit) of
		true ->
			Age = Generation-NeuronGen,
			Spread = PR*math:pi()*math:pow(AP,Age),%math:pi()*math:pow(0.5,Age),
			extract_CurGenNIdPs(N_Ids,Generation,AgeLimit,PR,AP,[{N_Id,Spread}|Acc]);
		false ->
			extract_CurGenNIdPs(N_Ids,Generation,AgeLimit,PR,AP,Acc)
	end;
extract_CurGenNIdPs([],_Generation,_AgeLimit,_PR,_AP,Acc)->
	Acc.

choose_randomNIdPs(MutationP,N_IdPs)->
	case choose_randomNIdPs(N_IdPs,MutationP,[]) of
		[] ->
			{NId,Spread} = lists:nth(rand:uniform(length(N_IdPs)),N_IdPs),
			[{NId,Spread}];
		Acc ->
			Acc
	end.
choose_randomNIdPs([{NId,Spread}|N_IdPs],MutationP,Acc)->
	U_Acc = case rand:uniform() < MutationP of
		true ->
			[{NId,Spread}|Acc];
		false ->
			Acc
		end,
	choose_randomNIdPs(N_IdPs,MutationP,U_Acc);
choose_randomNIdPs([],_MutationP,Acc)->
	Acc.
