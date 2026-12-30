-module(selection_algorithm).
-include("records.hrl").
-define(SURVIVAL_PERCENTAGE,0.5).
-export([competition/3]).

competition(ProperlySorted_AgentSummaries,NeuralEnergyCost,PopulationLimit)->
	TotSurvivors = round(length(ProperlySorted_AgentSummaries)*?SURVIVAL_PERCENTAGE),
	Valid_AgentSummaries = lists:sublist(ProperlySorted_AgentSummaries,TotSurvivors),
	Invalid_AgentSummaries = ProperlySorted_AgentSummaries -- Valid_AgentSummaries,
	{_,_,Invalid_AgentIds} = lists:unzip3(Invalid_AgentSummaries),
	[genotype:delete_Agent(Agent_Id) || Agent_Id <- Invalid_AgentIds],
	%io:format("Valid_AgentSummaries:~p~n",[Valid_AgentSummaries]),
	%ies]),o:format("Invalid_AgentSummaries:~p~n",[Invalid_AgentSummari
	TopAgentSummaries = lists:sublist(Valid_AgentSummaries,3),
	{_TopFitnessList,_TopTotNs,TopAgent_Ids} = lists:unzip3(TopAgentSummaries),
	%io:format("NeuralEnergyCost:~p~n",[NeuralEnergyCost]),

	{AlotmentsP, NextGenSize_Estimate} = calculate_alotments(Valid_AgentSummaries, NeuralEnergyCost, [], 0),

	NewGenAgent_Ids = case NextGenSize_Estimate == 0 of
		true ->
			NumSurvivors = length(Valid_AgentSummaries),
			BaseCopies = max(1, round(PopulationLimit / max(1, NumSurvivors))),
			EvenAlotments = [{1.0, F, TN, Id} || {_M, F, TN, Id} <- AlotmentsP],
			gather_survivors(EvenAlotments, 1.0 / BaseCopies, []);
		false ->
			Normalizer = case PopulationLimit of
				0 -> 1.0;
				_ -> NextGenSize_Estimate / PopulationLimit
			end,
			gather_survivors(AlotmentsP, Normalizer, [])
	end,
	{NewGenAgent_Ids, TopAgent_Ids}.

calculate_alotments([{Fitness,TotNeurons,Agent_Id}|Sorted_AgentSummaries],NeuralEnergyCost,Acc,NewPopAcc)->
	NeuralAlotment = case NeuralEnergyCost of
                         +0.0 -> 0.0;
						 0 -> 0.0; 
                         _ -> Fitness / NeuralEnergyCost
                     end,
	MutantAlotment = case TotNeurons of
                         +0.0 -> 0.0;
						 0 -> 0.0;
                         _ -> NeuralAlotment / TotNeurons
                     end,
	U_NewPopAcc = NewPopAcc+MutantAlotment,
	 calculate_alotments(Sorted_AgentSummaries,NeuralEnergyCost,[{MutantAlotment,Fitness,TotNeurons,Agent_Id}|Acc],U_NewPopAcc);
calculate_alotments([],_NeuralEnergyCost,Acc,NewPopAcc)->
	{Acc,NewPopAcc}.

gather_survivors([{MutantAlotment,Fitness,TotNeurons,Agent_Id}|AlotmentsP],Normalizer,Acc)->
	M = case Normalizer of
		+0.0 -> 0.0;
		0 -> 0.0;
		_ -> MutantAlotment / Normalizer
	end,
	Normalized_MutantAlotment = max(2, round(M)),
	SurvivingAgent_Ids = case Normalized_MutantAlotment >= 1 of
		true ->
			CopiesToCreate = Normalized_MutantAlotment - 1,
			MutantAgent_Ids = case CopiesToCreate >= 0 of
				true ->
					lists:filtermap(fun(_) ->
						try
							{true, population_monitor:create_MutantAgentCopy(Agent_Id)}
						catch
							Class:Reason:Stack ->
            					io:format("~n[MUTATE ERROR] Agent ~p -> ~p:~p~n~p~n",
                      				[Agent_Id, Class, Reason, Stack]),
            				false
						end
					end, lists:seq(1, CopiesToCreate));
					
				false ->
					[]
			end,
			[Agent_Id|MutantAgent_Ids];
		false ->
			io:format("Deleting agent:~p~n",[Agent_Id]),
			genotype:delete_Agent(Agent_Id),
			[]
	end,
	gather_survivors(AlotmentsP,Normalizer,lists:append(SurvivingAgent_Ids,Acc));
gather_survivors([],_Normalizer,Acc)->
	Acc.
	
top3(ProperlySorted_AgentSummaries, _NeuralEnergyCost, PopulationLimit) ->
    TotSurvivors = min(3, length(ProperlySorted_AgentSummaries)),
    {Valid_AgentSummaries, Invalid_AgentSummaries} = lists:split(TotSurvivors, ProperlySorted_AgentSummaries),
    
    {_, _, Invalid_AgentIds} = lists:unzip3(Invalid_AgentSummaries),
    {_, _, Valid_AgentIds} = lists:unzip3(Valid_AgentSummaries),
    
    [genotype:delete_Agent(Agent_Id) || Agent_Id <- Invalid_AgentIds],
    
    OffspringCount = max(0, PopulationLimit - TotSurvivors),
    NewGenAgent_Ids = breed(Valid_AgentIds, OffspringCount, []),
    
    {NewGenAgent_Ids, Valid_AgentIds}.

breed(_Valid_AgentIds, 0, Acc) ->
    Acc;
breed(Valid_AgentIds, OffspringIndex, Acc) ->
    Parent_AgentId = lists:nth(rand:uniform(length(Valid_AgentIds)), Valid_AgentIds),
    MutantAgent_Id = population_monitor:create_MutantAgentCopy(Parent_AgentId),
    breed(Valid_AgentIds, OffspringIndex - 1, [MutantAgent_Id | Acc]).
