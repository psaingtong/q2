-module(tot_topological_mutations).
-export([ncount_exponential/2, ncount_linear/2]).
-include("records.hrl").

%ncount_exponential/2 calculates TotMutations by putting the size of the NN to some power Power.
ncount_exponential(Power,Agent_Id)->
	A = genotype:dirty_read({agent,Agent_Id}),
	Cx = genotype:dirty_read({cortex,A#agent.cx_id}),
	TotNeurons = length(Cx#cortex.neuron_ids),
	TotMutations = rand:uniform(round(math:pow(TotNeurons,Power))),
	TotMutations.

%ncount_linear/2 calcualtes TotMutations by multiplying the size of the NN by the value Multiplier.
ncount_linear(Multiplier,Agent_Id)->
	A = genotype:dirty_read({agent,Agent_Id}),
	Cx = genotype:dirty_read({cortex,A#agent.cx_id}),
	TotNeurons = length(Cx#cortex.neuron_ids),
	TotMutations = TotNeurons*Multiplier,
	TotMutations.
