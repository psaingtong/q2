-module(q2).    
-behaviour(gen_server).
-include_lib("kernel/include/logger.hrl").

%% gen_server callbacks
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3]).
-export([start_link/0, start/0]).
-export([clear_cache/0, get_processed_csi_iq/2]).
-export([get_live_csi_iq/0, get_live_csi_iq/1]).
-define(BLOCK_SIZE, 20).

-record(state, {
    sock1,
    sock2,
    bg_cache = #{},
    master_cache = #{},
    rx1_buffer = [],
    rx2_buffer = []
}).

start_link() ->
    gen_server:start_link({local, ?MODULE}, ?MODULE, [], []).
start() ->
    gen_server:start({local, ?MODULE}, ?MODULE, [], []).
clear_cache() ->
    gen_server:call(?MODULE, clear_all_data, infinity).

get_processed_csi_iq(FilePath, RowIndex) ->
    gen_server:call(?MODULE, {process_csi_iq, FilePath, RowIndex}, infinity).

get_live_csi_iq() ->
    gen_server:call(?MODULE, get_live_csi_iq, infinity).

get_live_csi_iq(Id) ->
    gen_server:call(?MODULE, {get_live_csi_iq, Id}, infinity).

init([]) ->
    ets:new(csi_data_store, [named_table, set, public,
                             {read_concurrency, true},
                             {write_concurrency, auto}]),
    ets:new(iq_block_cache, [named_table, set, public,
                             {read_concurrency, true},
                             {write_concurrency, auto}]),
    Port1 = 1700,
    Port2 = 1701,
    case gen_udp:open(Port1, [binary, {active, once}, {reuseaddr, true}]) of
        {ok, Socket1} ->
            io:format("UDP Socket 1 (RX1) opened on port ~p.~n", [Port1]),
            case gen_udp:open(Port2, [binary, {active, once}, {reuseaddr, true}]) of
                {ok, Socket2} ->
                    io:format("UDP Socket 2 (RX2) opened on port ~p.~n", [Port2]),
                    inet:setopts(Socket1, [{active, once}]),
                    inet:setopts(Socket2, [{active, once}]),
                    
                    InitialState = #state{
                        sock1 = Socket1,
                        sock2 = Socket2,
                        bg_cache = #{}, 
                        master_cache = #{}
                    },
                    {ok, InitialState};
                
                {error, Reason2} ->
                    gen_udp:close(Socket1),
                    io:format("Error opening UDP socket 2: ~p~n", [Reason2]),
                    {stop, Reason2}
            end;
            
        {error, Reason} ->
            io:format("Error opening UDP socket: ~p~n", [Reason]),
            {stop, Reason}
    end.

handle_call(get_live_csi_iq, _From, State) ->
    RX1 = State#state.rx1_buffer,
    RX2 = State#state.rx2_buffer,
    L1 = length(RX1),
    L2 = length(RX2),
    Result = case {L1 >= ?BLOCK_SIZE, L2 >= ?BLOCK_SIZE} of
        {true, true} ->
            Batch = build_live_batch(lists:sublist(RX1, ?BLOCK_SIZE),
                                     lists:sublist(RX2, ?BLOCK_SIZE)),
            ValidLen = length(Batch),
            case ValidLen of
                ?BLOCK_SIZE ->
                    {ok, make_iq_scatter_from_batch(Batch)};
                _ ->
                    {waiting, {rx1, L1}, {rx2, L2}, {valid, ValidLen, ?BLOCK_SIZE}}
            end;
        _ ->
            {waiting, {rx1, L1}, {rx2, L2}, {need, ?BLOCK_SIZE}}
    end,
    {reply, Result, State};
handle_call({get_live_csi_iq, Id}, _From, State) ->
    Buffer = case Id of
        2 -> State#state.rx1_buffer; %% Port 1700 = LT
        3 -> State#state.rx2_buffer  %% Port 1701 = RT
    end,
    L = length(Buffer),
    Result = case L >= ?BLOCK_SIZE of
        true ->
            Batch = build_single_live_batch(lists:sublist(Buffer, ?BLOCK_SIZE)),
            ValidLen = length(Batch),
            case ValidLen of
                ?BLOCK_SIZE ->
                    {ok, make_iq_scatter_from_batch(Batch)};
                _ ->
                    {waiting, {port_id, Id}, {len, L}, {valid, ValidLen, ?BLOCK_SIZE}}
            end;
        false ->
            {waiting, {port_id, Id}, {len, L}, {need, ?BLOCK_SIZE}}
    end,
    {reply, Result, State};
handle_call({process_csi_iq, Path, Cindex}, _From, State) ->
    {TotalRows, NewState} = get_lines_from_cache(Path, State),
    Result = process_batch_iq(Path, TotalRows, Cindex),
    {reply, Result, NewState};
handle_call(clear_all_data, _From, State) ->
    io:format("Cleaning up ETS and Metadata Cache...~n"),
    ets:delete_all_objects(csi_data_store),
    ets:delete_all_objects(iq_block_cache),
    erlang:garbage_collect(),
    NewState = State#state{master_cache = #{}},
    io:format("Cache cleared. RAM freed.~n"),
    {reply, ok, NewState};
handle_call({stop, shutdown}, _From, State) ->
    {stop, shutdown, State}.

handle_cast({stop, shutdown}, State) ->
    {stop, shutdown, State}.

handle_info({udp, Socket, _IP, _InPortNo, Packet}, State) ->
    inet:setopts(Socket, [{active, once}]),
    {NewRX1, NewRX2} = case Socket of
        S when S == State#state.sock1 ->
            {lists:sublist([Packet | State#state.rx1_buffer], ?BLOCK_SIZE),
             State#state.rx2_buffer};
        S when S == State#state.sock2 ->
            {State#state.rx1_buffer,
             lists:sublist([Packet | State#state.rx2_buffer], ?BLOCK_SIZE)}
    end,
    {noreply, State#state{rx1_buffer = NewRX1, rx2_buffer = NewRX2}};
handle_info(_Info, State) ->
    {noreply, State}.

terminate(_Reason, _State) ->
    ok.

code_change(_OldV, State, _Extra) ->
    {ok, State}.

%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
build_single_live_batch(Packets) ->
    lists:filtermap(fun(P) ->
        case parse_esp32_binary(P) of
            {ok, {I, Q}} ->
                MinLen = min(length(I), length(Q)),
                Clean_I = lists:sublist(I, 1, MinLen),
                Clean_Q = lists:sublist(Q, 1, MinLen),
                CSIRatio = calculate_h_ratio(Clean_I, Clean_Q, Clean_I, Clean_Q),
                IQ_Pairs = lists:zip(Clean_I, Clean_Q),
                {true, {CSIRatio, IQ_Pairs, [0.0, 0.0]}};
            _ ->
                false
        end
    end, Packets).

build_live_batch(RX1, RX2) ->
    lists:filtermap(fun({P1, P2}) ->
        case {parse_esp32_binary(P1), parse_esp32_binary(P2)} of
            {{ok, {I_LT, Q_LT}}, {ok, {I_RT, Q_RT}}} ->
                MinLen = lists:min([length(I_LT), length(I_RT), length(Q_LT), length(Q_RT)]),
                Clean_I_LT = lists:sublist(I_LT, 1, MinLen),
                Clean_I_RT = lists:sublist(I_RT, 1, MinLen),
                Clean_Q_LT = lists:sublist(Q_LT, 1, MinLen),
                Clean_Q_RT = lists:sublist(Q_RT, 1, MinLen),
                CSIRatio = calculate_h_ratio(Clean_I_LT, Clean_Q_LT, Clean_I_RT, Clean_Q_RT),
                IQ_Diff = lists:zip(
                    [IL - IR || {IL, IR} <- lists:zip(Clean_I_LT, Clean_I_RT)],
                    [QL - QR || {QL, QR} <- lists:zip(Clean_Q_LT, Clean_Q_RT)]),
                {true, {CSIRatio, IQ_Diff, [0.0, 0.0]}};
            _ ->
                false
        end
    end, lists:zip(RX1, RX2)).

parse_esp32_binary(<<_Header:8/binary, Payload:128/binary, _Rest/binary>>) ->
    RawList = [V * 1.0 || <<V:8/signed-integer>> <= Payload],
    {ok, trim_raw(RawList)};
parse_esp32_binary(Bin) when is_binary(Bin) ->
    io:format("SKIP packet size: ~p bytes~n", [byte_size(Bin)]),
    skip;
parse_esp32_binary(_) ->
    skip.

get_lines_from_cache(Path, State) ->
    Cache = State#state.master_cache,
    case maps:is_key(Path, Cache) of
        true ->
            {maps:get(Path, Cache), State};
        false ->
            io:format("Bulk Loading: ~p... ~n", [Path]),
            {ok, Binary} = file:read_file(Path),
            LinesList = binary:split(Binary, <<"\n">>, [global, trim]),

            EtsData = prepare_bulk_data(Path, LinesList, 1, []),
            ets:insert(csi_data_store, EtsData),

            TotalRows = length(LinesList),
            io:format("Done (~p rows)~n", [TotalRows]),

            NewCache = maps:put(Path, TotalRows, Cache),
            {TotalRows, State#state{master_cache = NewCache}}
    end.

prepare_bulk_data(_Path, [], _Index, Acc) -> Acc;
prepare_bulk_data(Path, [Line | Rest], Index, Acc) ->
    CleanLine = binary:copy(string:trim(Line)),
    prepare_bulk_data(Path, Rest, Index + 1, [{{Path, Index}, CleanLine} | Acc]).


process_batch_iq(Path, TotalRows, _CIndex) ->
    NumBlocks = TotalRows div ?BLOCK_SIZE,
    case NumBlocks > 0 of
        true ->
            BlockIdx = rand:uniform(NumBlocks) - 1,
            get_or_compute_block(Path, BlockIdx);
        false ->
            error_incomplete
    end.

get_or_compute_block(Path, BlockIdx) ->
    CacheKey = {Path, BlockIdx},
    case ets:lookup(iq_block_cache, CacheKey) of
        [{CacheKey, CachedResult}] ->
            CachedResult;
        [] ->
            StartRow = (BlockIdx * ?BLOCK_SIZE) + 1,
            BatchData = get_rows_iq_fast(Path, StartRow, ?BLOCK_SIZE, []),
            case length(BatchData) of
                ?BLOCK_SIZE ->
                    IQ_Scatter = make_iq_scatter_from_batch(BatchData),
                    {_, _, [TX, TY]} = lists:last(BatchData),
                    Result = IQ_Scatter ++ [TX, TY],
                    ets:insert(iq_block_cache, {CacheKey, Result}),
                    Result;
                _ ->
                    error_incomplete
            end
    end.

get_rows_iq_fast(_Path, _Row, 0, Acc) ->
    lists:reverse(Acc);
get_rows_iq_fast(Path, Row, Remaining, Acc) ->
    try
        Line = ets:lookup_element(csi_data_store, {Path, Row}, 2),
        case parse_single_line_with_iq(Line) of
            {ok, Data} ->
                get_rows_iq_fast(Path, Row + 1, Remaining - 1, [Data | Acc]);
            skip ->
                get_rows_iq_fast(Path, Row + 1, Remaining, Acc)
        end
    catch
        error:badarg ->
            lists:reverse(Acc)
    end.

parse_single_line_with_iq(Line) ->
    case binary:match(Line, <<"target_x">>) of
        {_, _} -> skip;
        nomatch ->
            Columns = binary:split(Line, <<",">>, [global]),
            case length(Columns) of
                4 ->
                    TX = parse_float(lists:nth(2, Columns)),
                    TY = parse_float(lists:nth(3, Columns)),
                    Raw_LT = parse_csi_string(lists:nth(4, Columns)),
                    if length(Raw_LT) > 0 ->
                        {I_LT, Q_LT} = trim_raw(Raw_LT),
                        CSIRatio = calculate_h_ratio(I_LT, Q_LT, I_LT, Q_LT),
                        MinLen = min(length(I_LT), length(Q_LT)),
                        IQ_Diff = lists:zip(lists:sublist(I_LT, 1, MinLen), lists:sublist(Q_LT, 1, MinLen)),
                        {ok, {CSIRatio, IQ_Diff, [TX, TY]}};
                    true -> skip
                    end;
                N when N >= 5 ->
                    TX = parse_float(lists:nth(2, Columns)),
                    TY = parse_float(lists:nth(3, Columns)),
                    Raw_LT = parse_csi_string(lists:nth(4, Columns)),
                    Raw_RT = parse_csi_string(lists:nth(5, Columns)),
                    if length(Raw_LT) > 0, length(Raw_RT) > 0 ->
                        {I_LT, Q_LT} = trim_raw(Raw_LT),
                        {I_RT, Q_RT} = trim_raw(Raw_RT),
                        CSIRatio = calculate_h_ratio(I_LT, Q_LT, I_RT, Q_RT),
                        MinLen = lists:min([length(I_LT), length(I_RT), length(Q_LT), length(Q_RT)]),
                        Clean_I_LT = lists:sublist(I_LT, 1, MinLen),
                        Clean_I_RT = lists:sublist(I_RT, 1, MinLen),
                        Clean_Q_LT = lists:sublist(Q_LT, 1, MinLen),
                        Clean_Q_RT = lists:sublist(Q_RT, 1, MinLen),

                        IQ_Diff = lists:zip(
                            [IL - IR || {IL, IR} <- lists:zip(Clean_I_LT, Clean_I_RT)],
                            [QL - QR || {QL, QR} <- lists:zip(Clean_Q_LT, Clean_Q_RT)]),
                        {ok, {CSIRatio, IQ_Diff, [TX, TY]}};
                    true -> skip
                    end;
                _ -> skip
            end
    end.

parse_csi_string(Bin) ->
    Tokens = binary:split(Bin, <<" ">>, [global, trim]),
    [begin
        S = string:trim(binary_to_list(B)),
        case string:to_integer(S) of
            {I, _} when is_integer(I) -> I * 1.0;
            _ -> 0.0
        end
     end || B <- Tokens].

parse_float(Bin) ->
    S = string:trim(binary_to_list(Bin)),
    case string:to_float(S) of
        {F, _} -> F;
        _ -> 0.0
    end.

trim_raw(DiffList) ->
    {I_Raw, Q_Raw} = split_iq(DiffList, [], []),

    I_Pos_All = lists:sublist(I_Raw, 2, 31),
    I_Neg_All = lists:sublist(I_Raw, 34, 31),
    Q_Pos_All = lists:sublist(Q_Raw, 2, 31),
    Q_Neg_All = lists:sublist(Q_Raw, 34, 31),

    I_Neg_Clean = lists:sublist(I_Neg_All, 6, 21),
    I_Pos_Clean = lists:sublist(I_Pos_All, 1, 24),

    I_Clean = I_Neg_Clean ++ I_Pos_Clean,
    Q_Clean = lists:sublist(Q_Neg_All, 6, 21) ++ lists:sublist(Q_Pos_All, 1, 24),

    {I_Clean, Q_Clean}.

split_iq([I, Q | T], AccI, AccQ) ->
    split_iq(T, [I | AccI], [Q | AccQ]);
split_iq([], AccI, AccQ) ->
    {lists:reverse(AccI), lists:reverse(AccQ)};
split_iq([_Remainder], AccI, AccQ) ->
    {lists:reverse(AccI), lists:reverse(AccQ)}.

calculate_h_ratio(I1, Q1, I2, Q2) ->
    MinLen1 = min(length(I1), length(Q1)),
    MinLen2 = min(length(I2), length(Q2)),
    MinLen  = min(MinLen1, MinLen2),

    SafeI1 = lists:sublist(I1, 1, MinLen),
    SafeQ1 = lists:sublist(Q1, 1, MinLen),
    SafeI2 = lists:sublist(I2, 1, MinLen),
    SafeQ2 = lists:sublist(Q2, 1, MinLen),

    Pairs = lists:zip(lists:zip(SafeI1, SafeQ1), lists:zip(SafeI2, SafeQ2)),
    [begin
        Amp1 = math:sqrt(ValI1 * ValI1 + ValQ1 * ValQ1),
        Amp2 = math:sqrt(ValI2 * ValI2 + ValQ2 * ValQ2),
        if Amp2 > 0.000001 -> Amp1 / Amp2; true -> 0.0 end
     end || {{ValI1, ValQ1}, {ValI2, ValQ2}} <- Pairs].

%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
make_iq_scatter_from_batch(BatchData) ->
    IMG_SIZE = 30,
    HalfSize = (IMG_SIZE - 1) / 2.0,

    MaxAbs = lists:foldl(
        fun({_Ratio, IQ_Pairs, _Target}, AccMax) ->
            lists:foldl(
                fun({I, Q}, M) ->
                    max(M, max(abs(I), abs(Q)))
                end,
                AccMax,
                IQ_Pairs)
        end,
        1.0,
        BatchData),
    SafeMax = MaxAbs * 1.05,
    Scale = HalfSize / SafeMax,

    Img0 = array:new(IMG_SIZE * IMG_SIZE, {default, 0.0}),

    FilledImg = lists:foldl(
        fun({_Ratio, IQ_Norm_Pairs, _Target}, AccArr) ->
            lists:foldl(
                fun({I_n, Q_n}, Arr) ->
                    PX = max(0, min(IMG_SIZE - 1, round(HalfSize + I_n * Scale))),
                    PY = max(0, min(IMG_SIZE - 1, round(HalfSize + Q_n * Scale))),
                    inject_anisotropic_kernel(PX, PY, I_n, Q_n, IMG_SIZE, Arr)
                end,
                AccArr,
                IQ_Norm_Pairs)
        end,
        Img0,
        BatchData),
    normalize_img(array:to_list(FilledImg)).

inject_anisotropic_kernel(PX, PY, DeltaI, DeltaQ, IMG_SIZE, Arr) ->
    Kernel3x3 = get_anisotropic_kernel(DeltaI, DeltaQ),
    Offsets = [-1, 0, 1],
    lists:foldl(
        fun({DYIdx, DY}, AccA1) ->
            RowWeights = lists:nth(DYIdx, Kernel3x3),
            lists:foldl(
                fun({DXIdx, DX}, AccA2) ->
                    Weight = lists:nth(DXIdx, RowWeights) * 10.0,
                    X = PX + DX,
                    Y = PY + DY,
                    case (X >= 0 andalso X < IMG_SIZE andalso Y >= 0 andalso Y < IMG_SIZE) of
                        true ->
                            Pos = Y * IMG_SIZE + X,
                            OldVal = array:get(Pos, AccA2),
                            array:set(Pos, OldVal + Weight, AccA2);
                        false ->
                            AccA2
                    end
                end,
                AccA1,
                lists:zip(lists:seq(1, 3), Offsets))
        end,
        Arr,
        lists:zip(lists:seq(1, 3), Offsets)).

get_anisotropic_kernel(DeltaI, DeltaQ) ->
    Theta = math:atan2(DeltaQ, DeltaI),
    SigmaX = 1.2,
    SigmaY = 0.4,
    CosT = math:cos(Theta),
    SinT = math:sin(Theta),

    Offsets = [-1, 0, 1],
    KernelMatrix = [
        [
            calc_anisotropic_weight(U, V, CosT, SinT, SigmaX, SigmaY)
            || U <- Offsets
        ]
        || V <- Offsets
    ],

    FlatKernel = lists:flatten(KernelMatrix),
    Sum = max(1.0e-6, lists:sum(FlatKernel)),
    [ [W / Sum || W <- Row] || Row <- KernelMatrix ].

calc_anisotropic_weight(U, V, CosT, SinT, SigmaX, SigmaY) ->
    XRot = U * CosT + V * SinT,
    YRot = -U * SinT + V * CosT,
    TermX = (XRot * XRot) / (2.0 * SigmaX * SigmaX),
    TermY = (YRot * YRot) / (2.0 * SigmaY * SigmaY),
    math:exp(-(TermX + TermY)).

normalize_img(RawList) ->
    MaxVal = lists:max(RawList),
    case MaxVal > 0 of
        true  -> [V / MaxVal || V <- RawList];
        false -> RawList
    end.