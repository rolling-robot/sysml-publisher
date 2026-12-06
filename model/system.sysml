package System {
    private import ScalarValues::*;
    private import SI::*;
    private import UavDefinitions::*;
    private import Views::*;
    private import StandardViewDefinitions::*;
    private import Adoc::*;

    #adoc part <us> uavSystem {
        doc /*
        The complete unmanned air vehicle system: the UAV with its payload,
        and the ground remote control with its operator.
        */
        @PartMetadata {
            owner = "pete";
            revision = 4;
            reviewed = true;
            note = "flight-ready demonstrator";
        }
        rep language "asciidoc"
        /*
        = sysml-name:[]

        sysml-doc::[]

        sysml-metadata-table::PartMetadata[]

        == Properties

        [cols="1,1"]
        |===
        |mission range | sysml-value:missionRange[]
        |operators | sysml-value:operatorCount[]
        |deployment | sysml-value:deployment[]
        |flight ready | sysml-value:flightReady[]
        |===

        == Interfaces

        sysml-member-list::[filter="@SysML::InterfaceUsage"]

        == System diagram

        sysml-view::systemInterfaces[]

        == Parts

        sysml-view::systemParts[]
        */

        #adoc part <U1> uav :> UavKinds::uav {
            doc /*
            The air vehicle: the airframe, the electric propulsion, the
            avionics, the payload bay, the CAN bus, the power line and the two
            antennas.
            */
            rep language "asciidoc"
            /*
            == Air vehicle

            [cols="1,1"]
            |===
            |serial | sysml-value:serial[]
            |autonomous | sysml-value:autonomous[]
            |===

            == Interfaces

            sysml-member-list::[filter="@SysML::InterfaceUsage"]

            == Avionics diagram

            sysml-view::avionicsInterfaces[]

            == Requirements satisfied

            sysml-satisfies::[]
            */
            attribute serial : String default "UAV-001";
            attribute autonomous : Boolean default true;

            #adoc part fuselage :> UavPart {
                doc /*
                The fuselage carries the avionics, the battery, the power line
                and the payload bay, and mounts the wing and the tail.
                */
                attribute :>> mass = 8 [kg];
                attribute length : ISQ::LengthValue default 2.5 [m];
                attribute material : String default "carbon fiber";
                attribute watertight : Boolean default false;
            }

            #adoc part <W> wing :> UavPart {
                doc /*
                The wing gives the UAV its lift. It is built in two halves
                and carries the ailerons.
                */
                attribute :>> mass = 10 [kg];
                attribute span : ISQ::LengthValue default 5 [m];
                attribute area : ISQ::AreaValue default 1.5 [m^2];
                attribute meanChord : ISQ::LengthValue = area / span;
                attribute aspectRatio : Real = span * span / area;
                attribute airfoil : String default "NACA 2412";
                attribute size : Size;

                #adoc part <LW> left {
                    doc /*
                    The left wing half, with the left aileron.
                    */
                    attribute mass : ISQ::MassValue default 5 [kg];
                    attribute tipDevice : String default "none";
                }

                #adoc part <RW> right {
                    doc /*
                    The right wing half, with the right aileron.
                    */
                    attribute mass : ISQ::MassValue default 5 [kg];
                    attribute tipDevice : String default "none";
                }
            }

            #adoc part tail :> UavPart {
                doc /*
                The tail carries the horizontal and vertical stabilisers and the
                elevator and rudder.
                */
                attribute :>> mass = 2.5 [kg];
                attribute configuration : TailType default TailType::conventional;
                attribute area : ISQ::AreaValue default 0.4 [m^2];
                attribute incidence : ISQ::AngularMeasureValue default 0 ['°'];
            }

            #adoc part landingGear :> UavPart {
                doc /*
                The fixed tricycle landing gear lets the UAV take off and
                land on a prepared strip.
                */
                attribute :>> mass = 3 [kg];
                attribute wheels : Integer default 3;
                attribute retractable : Boolean default false;
                attribute track : ISQ::LengthValue default 1.2 [m];
            }

            #adoc part motor :> Motor {
                doc /*
                The brushless motor turns the propeller; the motor controller
                sets its speed.
                */
                @PartMetadata {
                    revision = 1;
                }
                port :>> powerIn : UavLinks::PowerPort;
            }

            #adoc part propeller :> Propeller {
                doc /*
                The folding propeller provides the thrust in cruise.
                */
            }

            #adoc part battery :> Battery {
                doc /*
                The twelve-cell pack powers the motor and the avionics.
                */
                @PartMetadata {
                    owner = "pete";
                    revision = 2;
                    reviewed = true;
                }
                port :>> powerOut : UavLinks::PowerPort;
            }

            #adoc part powerDistribution :> PowerDistribution {
                doc /*
                The power line: it splits the battery's current to the BEC and
                the motor controller.
                */
                port :>> battery : UavLinks::PowerPort;
                port :>> bec : UavLinks::PowerPort;
                port :>> motorController : UavLinks::PowerPort;
            }

            #adoc part bec :> Bec {
                doc /*
                The BEC regulates the battery voltage to 5 V for the avionics
                and the payload.
                */
                port :>> powerIn : UavLinks::PowerPort;
                port :>> flightController : UavLinks::PowerPort;
                port :>> imu : UavLinks::PowerPort;
                port :>> gps : UavLinks::PowerPort;
                port :>> payloadRadio : UavLinks::PowerPort;
                port :>> payload : UavLinks::PowerPort;
            }

            #adoc part motorController :> MotorController {
                doc /*
                The motor controller drives the motor from the battery current.
                */
                port :>> powerIn : UavLinks::PowerPort;
                port :>> motor : UavLinks::PowerPort;
                port :>> can : UavLinks::CanPort;
            }

            #adoc part flightController :> FlightController {
                doc /*
                The flight controller stabilises the UAV and flies the
                mission.
                */
                port :>> can : UavLinks::CanPort;
                port :>> powerIn : UavLinks::PowerPort;
            }

            #adoc part imu :> Imu {
                doc /*
                The IMU measures the UAV's rotation rates and
                accelerations.
                */
                port :>> can : UavLinks::CanPort;
                port :>> powerIn : UavLinks::PowerPort;
            }

            #adoc part gps :> Gps {
                doc /*
                The GPS receiver fixes the UAV's position.
                */
                port :>> can : UavLinks::CanPort;
                port :>> powerIn : UavLinks::PowerPort;
            }

            #adoc part payloadBay :> UavPart {
                doc /*
                The payload bay holds the mission payload and feeds it data and
                power.
                */
                attribute :>> mass = 1.5 [kg];
                attribute volume : ISQ::VolumeValue default 8 [L];
                attribute maxPayload : ISQ::MassValue default 8 [kg];
                attribute open : Boolean default false;

                #adoc part payload :> Payloads::Payload {
                    doc /*
                    The generic payload: a camera or a sensor package in the
                    bay.
                    */
                    @PartMetadata {
                        owner = "camera team";
                    }
                    port :>> data : Payloads::DataPort;
                    port :>> powerIn : UavLinks::PowerPort;
                }
            }

            #adoc part payloadRadio :> Payloads::PayloadRadio {
                doc /*
                The payload radio sends the payload's data to the ground over
                the data antenna, sits on the CAN bus and draws power from the
                BEC.
                */
                port :>> rf : UavLinks::RfPort;
                port :>> data : Payloads::DataPort;
                port :>> can : UavLinks::CanPort;
                port :>> powerIn : UavLinks::PowerPort;
            }

            #adoc part commandAntenna :> Antenna {
                doc /*
                The command antenna carries the pilot's control inputs.
                */
                @PartMetadata {
                    note = "spare";
                }
                port :>> rf : UavLinks::RfPort;
                attribute :>> mass = 0.1 [kg];
                attribute :>> frequency = 2400 [MHz];
                attribute :>> gain = 3;
            }

            #adoc part dataAntenna :> Antenna {
                doc /*
                The data antenna carries the telemetry and payload downlink.
                */
                port :>> rf : UavLinks::RfPort;
                attribute :>> mass = 0.15 [kg];
                attribute :>> frequency = 5800 [MHz];
                attribute :>> gain = 5;
            }

            #adoc interface batteryPower connect (battery.powerOut, powerDistribution.battery);

            #adoc interface becPower connect (powerDistribution.bec, bec.powerIn);

            #adoc interface motorControllerPower connect (powerDistribution.motorController, motorController.powerIn);

            #adoc interface motorPower connect (motorController.motor, motor.powerIn);

            #adoc interface flightControllerPower connect (bec.flightController, flightController.powerIn);

            #adoc interface imuPower connect (bec.imu, imu.powerIn);

            #adoc interface gpsPower connect (bec.gps, gps.powerIn);

            #adoc interface payloadRadioPower connect (bec.payloadRadio, payloadRadio.powerIn);

            #adoc interface payloadPower connect (bec.payload, payloadBay.payload.powerIn);

            #adoc interface canBusLink connect (flightController.can, imu.can, gps.can, payloadRadio.can, motorController.can);

            #adoc interface payloadDataLink connect (payloadBay.payload.data, payloadRadio.data);

            #adoc interface payloadRfLink connect (payloadRadio.rf, dataAntenna.rf);

            /* The UAV satisfies the endurance and mission-distance
             * requirements, the battery the recharge time. */
            satisfy flightEndurance;
            satisfy missionDistance;
            satisfy rechargeTime by battery;

            view avionicsInterfaces {
                expose uav;
                render asInterconnectionDiagram;
                attribute depth = 1;
                filter @PartUsage;
            }
        }

        #adoc part <RC> remoteControl {
            doc /*
            The ground remote control: two receivers and the pilot, with a
            console port for the operator link.
            */
            attribute mass : ISQ::MassValue default 2.5 [kg];
            attribute channels : Integer default 16;
            attribute batteryLife : ISQ::DurationValue default 8 [h];
            attribute range : ISQ::LengthValue default 10 [km];
            attribute screen : Boolean default true;
            port console : UavLinks::ConsolePort;

            #adoc part commandReceiver :> CommandReceiver {
                doc /*
                The receiver for the command link.
                */
                port :>> rf : UavLinks::RfPort;
            }

            #adoc part dataReceiver :> DataReceiver {
                doc /*
                The receiver for the data link.
                */
                port :>> rf : UavLinks::RfPort;
            }

            #adoc part <O> operator :> Operator {
                doc /*
                The pilot who flies the UAV.
                */
                port :>> console : UavLinks::ConsolePort;
            }
        }

        attribute missionRange : ISQ::LengthValue = uav.endurance * uav.cruiseSpeed;
        attribute operatorCount : Integer default 1;
        attribute deployment : String default "field";
        attribute flightReady : Boolean default true;

        #adoc interface commandLink connect (uav.commandAntenna.rf, remoteControl.commandReceiver.rf);

        #adoc interface dataLink connect (uav.dataAntenna.rf, remoteControl.dataReceiver.rf);

        #adoc interface operatorLink connect (remoteControl.operator.console, remoteControl.console);

        view systemInterfaces {
            expose uavSystem;
            render asInterconnectionDiagram;
        }

        view systemParts {
            expose uavSystem::*;
            render asElementTable;
        }
    }

    /* The requirements the UAV system shall meet, documented with #adoc:
     * each page is the AdocRequirement skeleton, the requirement
     * relationship macros composed. flightEndurance and missionDistance
     * are satisfied by the UAV; rechargeTime by its battery. */

    #adoc requirement flightEndurance {
        doc /* The UAV shall stay airborne for at least 90 minutes on one
             * battery charge. */
        assume constraint calmAir {
            doc /* The endurance holds in calm air, with no wind. */
        }
    }

    #adoc requirement missionDistance {
        doc /* The UAV shall cover at least 135 km in one mission without
             * landing. */
    }

    #adoc requirement rechargeTime {
        doc /* The UAV shall recharge its battery for the next mission
             * within one hour. */
    }

    /* The mission distance derives from the flight endurance: the range
     * follows from the endurance and the cruise speed. */
    connection enduranceToRange : DerivationConnections::Derivation
        connect flightEndurance to missionDistance;
}
