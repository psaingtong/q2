-module(neuron).
-include("records.hrl").
-export([gen/2, prep/1, loop/6, flush_buffer/0]).
-define(DELTA_MULTIPLIER,math:pi()*2).
-define(SAT_LIMIT,math:pi()*2).
-define(RO_SIGNAL,0).
-record(state,{
	id,
	cx_pid,
	af,
	pf,
	aggrf,
	heredity_type,
	si_pids=[],
	si_pidps_bl = [],
	si_pidps_current=[],
	si_pidps_backup=[],
	mi_pids=[],
	mi_pidps_current=[],
	mi_pidps_backup=[],
	output_pids=[],
	ro_pids=[]
}).
gen(ExoSelf_PId,Node)->
	spawn(Node,?MODULE,prep,[ExoSelf_PId]).

prep(ExoSelf_PId) ->
	rand:seed(exsss),
	receive 
		{ExoSelf_PId,{Id,Cx_PId,AF,PF,AggrF,HeredityType,SI_PIdPs,MI_PIdPs,Output_PIds,RO_PIds}} ->
			fanout(RO_PIds,{self(),forward,[?RO_SIGNAL]}),
			SI_PIds = lists:append([IPId || {IPId,_W} <- SI_PIdPs, IPId =/= bias],[ok]),
			MI_PIds = lists:append([IPId || {IPId,_W} <- MI_PIdPs, IPId =/= bias],[ok]),
			%io:format("SI_PIdPs:~p ~nMI_PIdPs:~p~n",[SI_PIdPs,MI_PIdPs]),
			S=#state{
				id=Id,
				cx_pid=Cx_PId,
				af=AF,
				pf=PF,
				aggrf=AggrF,
				heredity_type = HeredityType,
				si_pids=SI_PIds,
				si_pidps_bl = SI_PIdPs,
				si_pidps_current=SI_PIdPs,
				si_pidps_backup=SI_PIdPs,
				mi_pids=MI_PIds,
				mi_pidps_current=MI_PIdPs,
				mi_pidps_backup=MI_PIdPs,
				output_pids=Output_PIds,
				ro_pids=RO_PIds
			},
			loop(S,ExoSelf_PId,SI_PIds,MI_PIds,[],[])
	end.
loop(S,ExoSelf_PId,[ok],[ok],SIAcc,MIAcc)->
	PF = S#state.pf,
	AF = S#state.af,
	AggrF = S#state.aggrf,
	{PFName,PFParameters} = PF,
	%io:format("self:~p~n SIAcc:~p~n MIAcc:~p~n",[self(), SIAcc,MIAcc]),
	Ordered_SIAcc = lists:reverse(SIAcc),
	SI_PIdPs = S#state.si_pidps_current,
	SAggregation_Product = sat(signal_aggregator:AggrF(Ordered_SIAcc,SI_PIdPs),?SAT_LIMIT),
	SOutput = functions:AF(SAggregation_Product),
	
	Output_PIds = S#state.output_pids,
	[Output_PId ! {self(),forward,[SOutput]} || Output_PId <- Output_PIds],
	
	case PFName of
		none ->
			U_S=S;
		_ ->
			Ordered_MIAcc = lists:reverse(MIAcc),
			MI_PIdPs = S#state.mi_pidps_current,
			MAggregation_Product = sat(signal_aggregator:dot_product(Ordered_MIAcc,MI_PIdPs),?SAT_LIMIT),
			MOutput = functions:tanh(MAggregation_Product),
			U_SI_PIdPs = plasticity:PFName([MOutput|PFParameters],Ordered_SIAcc,SI_PIdPs,SOutput),
			%io:format("U_SI_PIdPs:~p~n",[U_SI_PIdPs]),
			U_S=S#state{
				si_pidps_current = U_SI_PIdPs
			}
	end,
	SI_PIds = S#state.si_pids,
	MI_PIds = S#state.mi_pids,
	neuron:loop(U_S,ExoSelf_PId,SI_PIds,MI_PIds,[],[]);
loop(S,ExoSelf_PId,[SI_PId|SI_PIds],[MI_PId|MI_PIds],SIAcc,MIAcc)->
	receive
		{SI_PId,forward,Input}->
			loop(S,ExoSelf_PId,SI_PIds,[MI_PId|MI_PIds],[{SI_PId,Input}|SIAcc],MIAcc);
		{MI_PId,forward,Input}->
			loop(S,ExoSelf_PId,[SI_PId|SI_PIds],MI_PIds,SIAcc,[{MI_PId,Input}|MIAcc]);
		{ExoSelf_PId,weight_backup}->
			U_S=case S#state.heredity_type of
				darwinian ->
					S#state{
						si_pidps_backup=S#state.si_pidps_bl,
						mi_pidps_backup=S#state.mi_pidps_current
					};
				lamarckian ->
					S#state{
						si_pidps_backup=S#state.si_pidps_current,
						mi_pidps_backup=S#state.mi_pidps_current
					}
			end,
			loop(U_S,ExoSelf_PId,[SI_PId|SI_PIds],[MI_PId|MI_PIds],SIAcc,MIAcc);
		{ExoSelf_PId,weight_restore}->
			U_S = S#state{
				si_pidps_bl=S#state.si_pidps_backup,
				si_pidps_current=S#state.si_pidps_backup,
				mi_pidps_current=S#state.mi_pidps_backup
			},
			loop(U_S,ExoSelf_PId,[SI_PId|SI_PIds],[MI_PId|MI_PIds],SIAcc,MIAcc);
		{ExoSelf_PId,weight_perturb,Spread}->
			Perturbed_SIPIdPs=perturb_IPIdPs(Spread,S#state.si_pidps_backup),
			Perturbed_MIPIdPs=perturb_IPIdPs(Spread,S#state.mi_pidps_backup),
			U_S=S#state{
				si_pidps_bl=Perturbed_SIPIdPs,
				si_pidps_current=Perturbed_SIPIdPs,
				mi_pidps_current=Perturbed_MIPIdPs
			},
			loop(U_S,ExoSelf_PId,[SI_PId|SI_PIds],[MI_PId|MI_PIds],SIAcc,MIAcc);
		{ExoSelf_PId,reset_prep}->
			neuron:flush_buffer(),
			ExoSelf_PId ! {self(),ready},
			RO_PIds = S#state.ro_pids,
			receive 
				{ExoSelf_PId, reset}->
					fanout(RO_PIds,{self(),forward,[?RO_SIGNAL]}),
					loop(S,ExoSelf_PId,S#state.si_pids,S#state.mi_pids,[],[]);
				{ExoSelf_PId, terminate}->
					ok;
				terminate ->
					ok
			after 10000 ->
					loop(S,ExoSelf_PId,S#state.si_pids,S#state.mi_pids,[],[])
			end,
			loop(S,ExoSelf_PId,S#state.si_pids,S#state.mi_pids,[],[]);
		{ExoSelf_PId,get_backup}->
			NId = S#state.id,
			ExoSelf_PId ! {self(),NId,S#state.si_pidps_backup,S#state.mi_pidps_backup},
			loop(S,ExoSelf_PId,[SI_PId|SI_PIds],[MI_PId|MI_PIds],SIAcc,MIAcc);
		{ExoSelf_PId,terminate}->
			%io:format("Neuron:~p is terminating.~n",[self()])
			ok;
		terminate ->
			ok
	end.
fanout([Pid|Pids],Msg)->
	Pid ! Msg,
	fanout(Pids,Msg);
fanout([],_Msg)->
	true.
flush_buffer()->
		receive 
			_ ->
				flush_buffer()
		after 0 ->
			done
	end.
perturb_IPIdPs(Spread,[])->[];
perturb_IPIdPs(Spread,Input_PIdPs)->
	Tot_Weights=lists:sum([length(WeightsP) || {_Input_PId,WeightsP}<-Input_PIdPs]),
	MP = 1/math:sqrt(Tot_Weights),
	perturb_IPIdPs(Spread,MP,Input_PIdPs,[]).
perturb_IPIdPs(Spread,MP,[{Input_PId,WeightsP}|Input_PIdPs],Acc)->
	U_WeightsP = perturb_weightsP(Spread,MP,WeightsP,[]),
	perturb_IPIdPs(Spread,MP,Input_PIdPs,[{Input_PId,U_WeightsP}|Acc]);
perturb_IPIdPs(_Spread,_MP,[],Acc)->
	lists:reverse(Acc).
perturb_weightsP(Spread,MP,[{W,LPs}|Weights],Acc)->
	U_W = case rand:uniform() < MP of
		true->
			sat((rand:uniform()-0.5)*2*Spread+W,-?SAT_LIMIT,?SAT_LIMIT);
		false ->
			W
	end,
	perturb_weightsP(Spread,MP,Weights,[{U_W,LPs}|Acc]);
perturb_weightsP(_Spread,_MP,[],Acc)->
	lists:reverse(Acc).
sat(Val,Limit)->
	sat(Val,-abs(Limit),abs(Limit)).
sat(Val,Min,Max)->
	if
		Val < Min -> Min;
		Val > Max -> Max;
		true -> Val
	end.
