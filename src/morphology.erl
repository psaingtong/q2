-module(morphology).
-include("records.hrl").
-export([get_InitActuators/1, get_InitSensors/1, get_Actuators/1, get_Sensors/1]).
-export([get_InitSubstrateCEPs/2, get_InitSubstrateCPPs/2, get_SubstrateCEPs/2]).
-export([generate_id/0, csi/1]).

get_InitSensors(Morphology)->
	Sensors = morphology:Morphology(sensors),
	Sensors.

get_InitActuators(Morphology)->
	Actuators = morphology:Morphology(actuators),
	Actuators.
get_Sensors(Morphology)->
	morphology:Morphology(sensors).

get_Actuators(Morphology)->
	morphology:Morphology(actuators).
get_InitSubstrateCPPs(Dimensions,Plasticity)->
	Substrate_CPPs = get_SubstrateCPPs(Dimensions,Plasticity),
	[lists:nth(1,Substrate_CPPs)].

get_InitSubstrateCEPs(Dimensions,Plasticity)->
	Substrate_CEPs = get_SubstrateCEPs(Dimensions,Plasticity),
	[lists:nth(1,Substrate_CEPs)].

get_SubstrateCPPs(Dimensions,Plasticity)->
	%io:format("Dimensions:~p, Plasticity:~p~n",[Dimensions,Plasticity]),
	if
		(Plasticity == iterative) or (Plasticity == abcn) ->
			Std=[
				#sensor{name=cartesian,type=substrate,vl=Dimensions*2+3},%{cartesian,Dimensions*2+3},
				#sensor{name=centripital_distances,type=substrate,vl=2+3},%{centripital_distances,2+3},
				#sensor{name=cartesian_distance,type=substrate,vl=1+3},%{cartesian_distance,1+3},
				#sensor{name=cartesian_CoordDiffs,type=substrate,vl=Dimensions+3},%{cartesian_CoordDiffs,Dimensions+3}
				#sensor{name=cartesian_GaussedCoordDiffs,type=substrate,vl=Dimensions+3},%{cartesian_GaussedCoordDiffs,Dimensions+3}
				#sensor{name=iow,type=substrate,vl=3}%{iow,3}
			],
			Adt=case Dimensions of
				2 ->
					[#sensor{name=polar,type=substrate,vl=Dimensions*2+3}];%[{polar,Dimensions*2+3}];
				3 ->
					[#sensor{name=spherical,type=substrate,vl=Dimensions*2+3}];%[{spherical,Dimensions*2+3}]
				4 -> 	[#sensor{name=spherical,type=substrate,vl=Dimensions*2}, 
         				 	#sensor{name=polar,type=substrate,vl=Dimensions*2}];
				_ -> 
					[#sensor{name=spherical,type=substrate,vl=Dimensions*2}]
			end,
			lists:append(Std,Adt);
		(Plasticity == none) or (Plasticity == modular_none)->
			Std=[
				#sensor{name=cartesian_with_prior,type=substrate,vl=Dimensions*2+6},
				#sensor{name=centripital_distances,type=substrate,vl=2},%{centripital_distances,2},
				#sensor{name=cartesian_distance,type=substrate,vl=1},%{cartesian_distance,1},
				#sensor{name=cartesian_CoordDiffs,type=substrate,vl=Dimensions},%{cartesian_CoordDiffs,Dimensions+3}
				#sensor{name=cartesian_GaussedCoordDiffs,type=substrate,vl=Dimensions}%{cartesian_GaussedCoordDiffs,Dimensions+3}
			],
			Adt=case Dimensions of
				2 ->
					[#sensor{name=polar,type=substrate,vl=Dimensions*2}];%[{polar,Dimensions*2}];
				3 ->
					[#sensor{name=spherical,type=substrate,vl=Dimensions*2}];%[{spherical,Dimensions*2}]
				4 -> 	[#sensor{name=spherical,type=substrate,vl=Dimensions*2}, 
         				 	#sensor{name=polar,type=substrate,vl=Dimensions*2}];
				_ -> 
					[#sensor{name=spherical,type=substrate,vl=Dimensions*2}]
			end,
			lists:append(Std,Adt);
		(Plasticity == hebbian_w) or
		(Plasticity == hebbian)  ->
			IOW = 3,
            		Std = [
                		#sensor{name=cartesian_with_prior, type=substrate, vl=Dimensions*2+6+IOW},
                		#sensor{name=centripital_distances, type=substrate, vl=2+IOW},
                		#sensor{name=cartesian_distance, type=substrate, vl=1+IOW},
                		#sensor{name=cartesian_CoordDiffs, type=substrate, vl=Dimensions+IOW},
                		#sensor{name=cartesian_GaussedCoordDiffs, type=substrate, vl=Dimensions+IOW}
            		],
            		Adt = case Dimensions of
                		2 -> [#sensor{name=polar, type=substrate, vl=Dimensions*2+IOW}];
                		3 -> [#sensor{name=spherical, type=substrate, vl=Dimensions*2+IOW}];
                		4 -> [#sensor{name=spherical, type=substrate, vl=Dimensions*2+IOW	},
                      			#sensor{name=polar, type=substrate, vl=Dimensions*2+IOW}];
                		_ -> [#sensor{name=spherical, type=substrate, vl=Dimensions*2+IOW}]
            end,
            lists:append(Std, Adt)

	end.

get_SubstrateCEPs(Dimensions,Plasticity)->
	case Plasticity of
		iterative ->
			[#actuator{name=delta_weight,type=substrate,vl=1}]; %[{delta_weight,1}];
		abcn ->
			[#actuator{name=set_abcn,type=substrate,vl=5}]; %[{abcn,4}];
		none ->
			[#actuator{name=set_weight,type=substrate,vl=1}]; %[{weight,1}]
		modular_none ->
			[#actuator{name=weight_expression,type=substrate,vl=2}]; %[{weight_conexpr,2}]
		hebbian_w    ->
			[#actuator{name=set_weight,type=substrate, vl=1}];
        hebbian      ->
    		[#actuator{name=set_weight,type=substrate, vl=1}]
	end.
csi(actuators)->
	[
		#actuator{name=csi_Out,type=standard,scape={private,csi_sim},format=no_geo,vl=1,parameters=[2]}
	];
csi(sensors)->
	PCI_Sensors = [#sensor{name=csi_PCI,type=standard,scape={private,csi_sim},format={symmetric,[HRes,VRes]},vl=HRes*VRes,parameters=[HRes,VRes,Source]} || HRes <-[30], VRes<-[30], Source<-[2]],	
	PCI_Sensors.
	
generate_id() ->
    genotype:generate_UniqueId().
