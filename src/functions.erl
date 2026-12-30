-module(functions).
-export([cartesian/2, cartesian_with_prior/2, cartesian/3, cartesian_with_prior/3, scale/3, sat/3, gaussian/1, gaussian/2]).
-export([sin/1,cos/1, absolute/1, tanh/1, avg/1, std/1]).

cartesian(I_Coord,Coord)->
	lists:append(I_Coord,Coord).
cartesian_with_prior(I_Coord, Coord) ->
    %% TX position (normalized)
    TX  = [1.0, -1.0],
    RX1 = [-1.0, -1.0],
    RX2 = [1.0,  1.0],
    I_Coord ++ Coord ++ TX ++ RX1 ++ RX2.
cartesian(I_Coord, Coord, IOW) ->
    lists:append([I_Coord, Coord, IOW]).

cartesian_with_prior(I_Coord, Coord, IOW) ->
    TX  = [1.0, -1.0],
    RX1 = [-1.0, -1.0],
    RX2 = [1.0,  1.0],
    lists:append([I_Coord, Coord, TX, RX1, RX2, IOW]).
gaussian(Val)->
	gaussian(2.71828183,Val).

gaussian(Const,Val)->
	V = case Val > 10 of
		true ->
			10;
		false ->
			case Val < -10 of
				true ->
					-10;
				false ->
					Val
			end
	end,
	math:pow(Const,-V*V).
sin(Val)->
	math:sin(Val).
cos(Val)->
	math:cos(Val).
absolute(Val)->
	abs(Val).
scale([H|T],Max,Min)->
	[scale(Val,Max,Min)||Val<-[H|T]];
scale(Val,Max,Min)-> %Nm = (Y*2 - (Max + Min))/(Max-Min)
	case Max == Min of
		true ->
			0;
		false ->
			(Val*2 - (Max+Min))/(Max-Min)
	end.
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
tanh(Val)->		
	math:tanh(Val).

avg([]) ->
    undefined;
avg(List) when is_list(List) ->
    lists:sum(List) / length(List).
std([]) ->
    undefined;
std(List) ->
    Avg = avg(List),
    std(List, Avg, []).

std([Val|List], Avg, Acc) ->
    std(List, Avg, [math:pow(Val - Avg, 2) | Acc]);
std([], _Avg, Acc) when length(Acc) > 0 ->
    Variance = lists:sum(Acc) / length(Acc),
    math:sqrt(Variance).