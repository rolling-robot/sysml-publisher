// Fixture for a representation body as a list item's line plus attached
// block (MC-33): a list macro's rep attribute with a body whose first
// non-blank line is an AsciiDoc header — one = line, the same line the
// page rendering reads for the page title (PG-10) — gives the item the
// header's title as its text and the body's content after that line as
// its attached block, the macros in both describing the item's element.
// A body without a header stays wholly the item's text, as before. The
// // notes state the expected lists; the tests in macros/rep_list_test.go
// check them.
package H {

    // Wheel has a header body with content; Cap a header-only body;
    // Bolt a plain body without a header; None no representation at all;
    // w inherits Wheel's header body, its item describing w, not Wheel.
    package Parts {
        part def Wheel {
            rep language "adoc"
                /*
                = *Round* wheel, < 4 kg

                - identity: sysml-qualified-name:[]
                */
        }
        part def Cap {
            rep language "adoc" /* = A cap */
        }
        part def Bolt {
            rep language "adoc" /* *bold* bolt */
        }
        part def None;
        part w : Wheel;
        // sysml-members-list::[adoc], in declaration order: Wheel's item
        // is *Round* wheel, < 4 kg processed and escaped, with the
        // identity list attached under it naming H::Parts::Wheel,
        // Wheel's page linked from this page (MC-18); Cap's item is A
        // cap, nothing attached; Bolt's item is bold bolt, wholly text
        // as before; None falls back to its name; w's item is Wheel's
        // body, inherited — the same title, with the identity list
        // naming H::Parts::w, w's page linked. One warning: 1 of 5 list
        // items have no representation in language "adoc".
    }

    // i1's body has a header and one paragraph after it; Box's port p a
    // header-only body, which its page shows as the title (PG-10).
    package Iface {
        port def P;
        part def Box {
            port p : P {
                rep language "adoc" /* = The port */
            }
        }
        part x : Box;
        part y : Box;
        interface i1 connect (x.p, y.p) {
            rep language "adoc"
                /*
                = The main interface

                joins sysml-qualified-name:[]
                */
        }
        // sysml-ifaces::[adoc] on Box's page: The main interface, with
        // "joins H::Iface::i1" attached under it, i1's page linked from
        // Box's page (MC-18); no warning.
    }
}
