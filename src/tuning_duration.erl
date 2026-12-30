-module(tuning_duration).
-include("records.hrl").
-export([const/3]).

const(Parameter,_N_Ids,_Generation)->
	ConstMaxAttempts = Parameter,
	ConstMaxAttempts.