-module(csi).
-include("records.hrl").
-export([sim/1, sim/2]).

-define(SCALE_X, 1848.0).
-define(SCALE_Y, 1046.0).
-define(MAX_STEPS, 200).

-record(account, {
    index = 0,
    steps = 0,
    ldata = 0,
    target_x = 0.0,
    target_y = 0.0,
    score_low = 0.0,
    count_low = 0,
    score_high = 0.0,
    count_high = 0
}).

sim(ExoSelf) ->
    sim(ExoSelf, #account{}).

sim(ExoSelf, A) ->
    receive
        {From, sense, Source} ->
            case Source of
                S when S == 2; S == 3 ->
                    NextRow = A#account.index + 1,
                    FilePath = case Source of
                        2 -> "data/master_lt_01.csv";
                        3 -> "data/master_rt_01.csv"
                    end,
                    Result1 = q2:get_processed_csi_iq(FilePath, NextRow),
                    io:format("Row ~p, Result1: ~p~n", [NextRow, Result1]),
                    case Result1 of
                        %%%%%%%%%%%%%
                        error_incomplete ->
                            sim(ExoSelf, A#account{ldata = 1});
                        %%%%%%%%%%%%%%%%%%
                        IQ_Img when is_list(IQ_Img), length(IQ_Img) >= 902 ->
                            {Img900, [TX, TY | _]} = lists:split(900, IQ_Img),
                            Norm = [math:tanh(V * 3.0) || V <- Img900],
                            From ! {self(), Norm},
                            NewA = A#account{
                                index = NextRow,
                                target_x = TX,
                                target_y = TY
                            },
                            sim(ExoSelf, NewA);
                        _ ->
                            From ! {self(), lists:duplicate(900, 0.0)},
                            sim(ExoSelf, A#account{index = NextRow, ldata = 1})
                    end;
                _ ->
                    undefined
            end;

        {From, trade, _Name, Output, OutTo} ->
            {Target, Scale, Pred} = case OutTo of
                [4] ->
                    {A#account.target_y * ?SCALE_Y, ?SCALE_Y, decode_pred(Output) * ?SCALE_Y};
                _ ->
                    {A#account.target_x * ?SCALE_X, ?SCALE_X, decode_pred(Output) * ?SCALE_X}
            end,

            ErrNorm = abs(Pred - Target),
            AbsErr = ErrNorm ,
            io:format("Row ~p, Target: ~p, Pred: ~p, AbsErr: ~p~n", [A#account.index, Target, Pred, AbsErr]),   

            StepScore = 1000.0 / (1.0 + (AbsErr / 50.0)),
            {SL, CL, SH, CH} = case Target < (Scale * 0.5) of
                true  -> {A#account.score_low + StepScore, A#account.count_low + 1,
                          A#account.score_high, A#account.count_high};
                false -> {A#account.score_low, A#account.count_low,
                          A#account.score_high + StepScore, A#account.count_high + 1}
            end,

            NextSteps = A#account.steps + 1,
            case NextSteps >= ?MAX_STEPS of
                true ->
                    AvgLow  = SL / max(1, CL),
                    AvgHigh = SH / max(1, CH),
                    Fitness = min(AvgLow, AvgHigh),
                    From ! {self(), Fitness, 1},
                    sim(ExoSelf, #account{index = A#account.index});
                false ->
                    From ! {self(), 0.0, 0},
                    sim(ExoSelf, A#account{
                        steps = NextSteps,
                        score_low = SL,
                        count_low = CL,
                        score_high = SH,
                        count_high = CH
                    })
            end;

        terminate ->
            ok
    end.

decode_pred([Val]) ->
    max(0.0, min(1.0, Val));
decode_pred(Output) when is_list(Output), length(Output) > 1 ->
    N = length(Output),
    Temp = 10.0,
    MaxV = lists:max(Output),
    Exps = [math:exp((V - MaxV) * Temp) || V <- Output],
    SumE = lists:sum(Exps),
    case SumE > 1.0e-6 of
        true ->
            Indices = lists:seq(0, N - 1),
            WeightedSum = lists:sum([Idx * E || {Idx, E} <- lists:zip(Indices, Exps)]),
            (WeightedSum / SumE) / (N - 1);
        false ->
            0.5
    end.
