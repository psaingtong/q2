-module(sensor).
-include("records.hrl").
-export([gen/2, prep/1, loop/10, csi_PCI/4]).


gen(ExoSelf_PId,Node)->
	spawn(Node,?MODULE,prep,[ExoSelf_PId]).

prep(ExoSelf_PId) ->
    receive 
        {ExoSelf_PId,{Id,Cx_PId,Scape,SensorName,VL,Parameters,Fanout_PIds,OpMode}} ->
            put(opmode,OpMode),
            loop(Id,ExoSelf_PId,Cx_PId,Scape,SensorName,VL,Parameters,Fanout_PIds, [], undefined)
    end.

loop(Id, ExoSelf_PId, Cx_PId, Scape, SensorName, VL, Parameters, Fanout_PIds, LastInput, SubPId) ->
    receive
        {Cx_PId, sync} ->
            SensoryVector = sensor:SensorName(ExoSelf_PId, VL, Parameters, Scape),
            case SensoryVector of
                [] -> ok; 
                _ -> 
                    [Pid ! {self(), forward, SensoryVector} || Pid <- Fanout_PIds],
                    if SubPId /= undefined -> SubPId ! {self(), forward, SensoryVector};
                       true -> ok
                    end
            end,
            loop(Id, ExoSelf_PId, Cx_PId, Scape, SensorName, VL, Parameters, Fanout_PIds, LastInput, SubPId);

        {_, set_input, InputVector, NewSubPId} ->
            loop(Id, ExoSelf_PId, Cx_PId, Scape, SensorName, VL, Parameters, Fanout_PIds, InputVector, NewSubPId);

        {ExoSelf_PId, terminate} ->
            ok
    end.


csi_PCI(Exoself_Id,VL,Parameters,Scape)->
	[_,_,Source] = Parameters,
	case get(opmode) of
		gt	->
			Scape ! {self(),sense, Source};
		benchmark ->
			Scape ! {self(),sense, Source}
	end, 
	receive 
		{_From,Result}->
			Result
	end.
 