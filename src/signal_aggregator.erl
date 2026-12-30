-module(signal_aggregator).

-export([dot_product/2, dot_product/3]).

dot_product(IAcc, IPIdPs) ->
    dot_product(IAcc, IPIdPs, 0).

dot_product([{IPId, Input} | IAcc], [{IPId, WeightsP} | IPIdPs], Acc) ->
    Dot = dot(Input, WeightsP, 0),
    dot_product(IAcc, IPIdPs, Dot + Acc);
dot_product([], [{bias, [{Bias, _LPs}]}], Acc) ->
    Acc + Bias;
dot_product([], [], Acc) ->
    Acc;
dot_product(_, _, Acc) -> 
    Acc.

dot([I|Input], [{W, _LPs}|WeightsP], Acc) ->
    dot(Input, WeightsP, I*W + Acc);
dot([], [], Acc) ->
    Acc;
dot(_, _, Acc) -> 
    Acc.