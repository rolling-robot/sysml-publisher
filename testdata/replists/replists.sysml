// Fixture for the rep attribute of the list macros (MC-33):
// sysml-members-list, sysml-iface-ends, sysml-ifaces, sysml-derived-from,
// sysml-derives, sysml-satisfied-by, sysml-satisfies and
// sysml-assumptions take rep (the first positional attribute) naming a
// language: each list item's text is the item element's representation in
// that language, read as inline AsciiDoc (MC-16) — the element's own
// representation, else the nearest inherited one; an element without one
// falls back to the item's default text, and the macro warns once. The
// // notes state the expected lists; the tests in macros/rep_list_test.go
// check them.
package R {
    // Every def but Frame has an adoc representation, and each usage
    // inherits its def's.
    package Parts {
        part def Wheel {
            rep language "adoc" /* *round* and a < b */
        }
        part def Frame;
        part def Skid {
            rep language "adoc" /* named sysml-qualified-name:[] */
        }
        part def Mount {
            rep language "adoc" /* `w = 2 * pi r` */
        }
        part w : Wheel;
        part f : Frame;
        part s : Skid;
        part m : Mount;
        // sysml-members-list::[adoc], in declaration order:
        //   Wheel: *round* and a < b, processed and escaped
        //   Frame: no representation, its own or inherited: the name
        //   Skid:  the sysml-name in the body names the item's element:
        //          named R::Parts::Skid
        //   Mount: monospace
        //   w, s, m: their def's representations, inherited
        //   f: nothing to inherit, the name
        // -> round and a < b | Frame | named R::Parts::Skid | w = 2 * pi r |
        //    round and a < b | f | named R::Parts::s | w = 2 * pi r
        // and one warning: 2 of 8 list items have no representation in
        // language "adoc".
        // sysml-members-list::[java]: every item falls back to its
        // default text — Wheel, Frame, Skid, Mount, w (Wheel), f (Frame),
        // s (Skid), m (Mount) — and one warning: no list item has a
        // representation in language "java". Without a rep attribute the
        // list is the same, without a warning.
    }

    // Box's port p has a representation, its port q has none; y's own
    // port s has none. i1's and c2's ends chain x.p and y.p, both to
    // Box's p — the same feature, so both ends show its representation.
    // i1 has a representation, c1 and c2 none; y has one, x and z none.
    package Iface {
        port def P;
        part def Box {
            port p : P {
                rep language "adoc" /* the p port */
            }
            port q : P;
        }
        part x : Box;
        part y : Box {
            rep language "adoc" /* the y */
            port s : P;
        }
        part z : Box {
            port t : P;
        }
        interface i1 connect (x.p, y.p) {
            rep language "adoc" /* the i1 connection */
        }
        connection c1 connect y.s to z.t;
        connection c2 connect x.p to y.s;
        // sysml-iface-ends::i1[adoc], on any page: both ends chain to
        // Box's p, the same feature, so both items show its
        // representation, no warning. sysml-iface-ends::c2[adoc]: the end
        // x.p shows Box's p's representation, the end y.s falls back to
        // its path: the p port | y.s, one warning: 1 of 2 list items have
        // no representation in language "adoc". depth is the second
        // positional attribute now: sysml-iface-ends::c2[adoc, 1] gives
        // the p port | s. Without a rep attribute: x.p | y.s.
        // sysml-ifaces::[adoc] on Box's page: the i1 connection |
        // c2 -> y (c2 falls back), one warning: 1 of 2 list items have no
        // representation in language "adoc". Without it on y's page:
        // c1 -> z | c2 -> Box.
    }

    // req, req3 and sat have adoc representations; req2 and bare have
    // none; req4 is typed by RBase, so it inherits its representation.
    package Reqs {
        requirement def RBase {
            rep language "adoc" /* the base requirement */
        }
        requirement req {
            rep language "adoc" /* the requirement */
            doc /*The system shall do X.*/
        }
        requirement req2 {
            doc /*The fallback shall do Y.*/
        }
        requirement req3 {
            rep language "adoc" /* the derived one */
        }
        requirement req4 : RBase;
        // req3 derives from req; req4 derives from req2.
        connection d1 : DerivationConnections::Derivation
            connect req to req3;
        connection d2 : DerivationConnections::Derivation
            connect req2 to req4;
        part sat {
            rep language "adoc" /* the satisfier */
            satisfy req;
            satisfy req2;
        }
        part bare;
        satisfy req by bare;
        // sysml-derived-from::[adoc] on req3's page: the requirement (no
        // warning); on req4's page: req2 falls back, and one warning: no
        // list item has a representation in language "adoc".
        // sysml-derives::[adoc] on req's page: the derived one (no
        // warning); sysml-derives::req2[adoc] on req's page: req4 shows
        // RBase's representation, inherited: the base requirement.
        // sysml-satisfied-by::[adoc] on req's page: the satisfier | bare
        // (bare falls back), one warning: 1 of 2 list items have no
        // representation in language "adoc"; with java, both fall back —
        // sat | bare — and one warning: no list item has a
        // representation in language "java".
        // sysml-satisfies::[adoc] on sat's page: the requirement |
        // req2: The fallback shall do Y. (req2 falls back, doc shown as
        // default), one warning: 1 of 2 list items have no representation
        // in language "adoc". rep overrides the doc attribute, so
        // [adoc, false] still shows the fallback's documentation —
        // the requirement | req2: The fallback shall do Y. — and a doc
        // value that is no true or false is not validated. The doc
        // attribute, second positional now, is only read without rep.
        requirement holder {
            rep language "adoc" /* the holder */
            assume constraint named {
                rep language "adoc" /* the named assumption */
                doc /*avoid.*/
            }
            assume constraint {
                rep language "adoc" /* the plain assumption */
            }
            assume constraint bare3 {
                doc /*fallback.*/
            }
            // sysml-assumptions::[adoc]: the named assumption | the
            // plain assumption | bare3 (bare3 falls back to its name: no
            // assumption doc is exported yet, AGENTS.md §13, 17), one
            // warning: 1 of 3 list items have no representation in
            // language "adoc". Without the rep attribute: named | bare3
            // (the unnamed one has no name and no readable doc).
        }
    }
}
