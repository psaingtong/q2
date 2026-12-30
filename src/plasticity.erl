-module(plasticity).
-include("records.hrl").
-export([none/1, hebbian_w/1, sat/3]).
-define(SAT_LIMIT,math:pi()*2).

none({_N_Id,mutate})->
	exit("Neuron does not support plasticity.");
none(neural_parameters)->
	[];
none(weight_parameters)->
	[].

hebbian_w({N_Id,mutate})->
	rand:seed(exsss),
	N = genotype:read({neuron,N_Id}),
	InputIdPs = N#neuron.input_idps,
	U_InputIdPs=perturb_parameters(InputIdPs,?SAT_LIMIT),
	N#neuron{input_idps = U_InputIdPs};
hebbian_w(neural_parameters)->
	[];
hebbian_w(weight_parameters)->
	[(rand:uniform()-0.5)].

perturb_parameters(InputIdPs,Spread)->
		TotParameters = lists:sum([ lists:sum([length(Ps) || {_W,Ps} <- WPs]) || {_Input_Id,WPs} <- InputIdPs]),
		MutationProb = 1/math:sqrt(TotParameters),
		[{Input_Id,[{W,perturb(Ps,MutationProb,Spread,[])}|| {W,Ps} <- WPs]} || {Input_Id,WPs} <- InputIdPs].
	
		perturb([Val|Vals],MutationProb,Spread,Acc)->
			case rand:uniform() < MutationProb of
				true ->
					U_Val = sat((rand:uniform()-0.5)*2*Spread+Val,Spread,Spread),
					perturb(Vals,MutationProb,Spread,[U_Val|Acc]);
				false ->
					perturb(Vals,MutationProb,Spread,[Val|Acc])
			end;
		perturb([],_MutationProb,_Spread,Acc)->
			lists:reverse(Acc).


sat(Val,Max,Min)->
		case Val > Max of
			true ->
				Max;
			false ->
				case Val < Min of
					true ->
						Min;
					false ->
						Val
				end
		end.