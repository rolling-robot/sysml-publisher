package Payloads {
    private import ScalarValues::*;
    private import SI::*;
    private import UavDefinitions::*;
    private import UavLinks::*;
    private import Adoc::*;

    port def DataPort;

    abstract #adoc part <PL> Payload : Adoc::AdocPart {
        doc /*
        A generic payload that fits the UAV's payload bay. It sends its data
        over one port, draws power from the air vehicle and links to the
        payload radio.
        */
        attribute mass : ISQ::MassValue default 3 [kg];
        attribute power : ISQ::PowerValue default 15 [W];
        attribute dataRate : ISQ::TransferRateValue default 5000 [B/s];
        port data : DataPort;
        port powerIn : PowerPort;
    }

    abstract #adoc part <CP> CameraPayload :> Payload {
        doc /*
        A camera payload: heavier and hungrier than the generic payload, with
        a fixed lens.
        */
        attribute :>> mass = 3.5 [kg];
        attribute :>> power = 20 [W];
        attribute resolution : Integer default 12;
        attribute fieldOfView : ISQ::AngularMeasureValue default 84 ['°'];
    }

    abstract #adoc part <PR> PayloadRadio :> UavPart {
        doc /*
        The payload radio carries the payload's data to the ground station
        over the data antenna. It sits on the CAN bus and draws power from
        the BEC.
        */
        attribute :>> mass = 0.6 [kg];
        attribute :>> power = 8 [W];
        attribute frequency : ISQ::FrequencyValue default 5800 [MHz];
        attribute dataRate : ISQ::TransferRateValue default 250000 [B/s];
        attribute encrypted : Boolean default true;
        port rf : RfPort;
        port data : DataPort;
        port can : CanPort;
        port powerIn : PowerPort;
    }
}
