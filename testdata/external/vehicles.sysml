// A model read by another module through the public packages only
// (macros_test: Example, the custom macro tests): sysml.Open,
// macros.Register with the host's Pages, Registry.Inline and Block.
// Car and Wheel have pages in the tests; nothing else does. Car's
// representation shows a custom macro inside a sysml-rep body: its Scope
// is the body's element, its Page the page being converted (MC-2).
package Vehicles {
    part def <W> Wheel;
    part def Car {
        rep language "adoc" /* the car: my-where:[] */
        attribute mass = 1200;
        part front : Wheel;
        part rear : Wheel;
    }
}
