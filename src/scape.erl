-module(scape).
-include("records.hrl").
-export([gen/2, prep/1, csi_sim/1]).

gen(ExoSelf_PId,Node)->
	spawn(Node,?MODULE,prep,[ExoSelf_PId]).

prep(ExoSelf_PId) ->
	receive 
		{ExoSelf_PId,Name} ->
			scape:Name(ExoSelf_PId)
	end.

csi_sim(Exoself_PId)->
	csi:sim(Exoself_PId).