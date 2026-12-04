// sysml-members-list (MC-12). Expected lists, as "name (types)" items; the
// types are the API's type of the member, which folds a written type
// specialized by another written one (Sport :> Wheel):
//
// The target names the element whose members are shown, the page's element
// without one. The filter attribute (also the second positional, after rep)
// is a SysML v2 element-filter expression, judged per member as expose
// judges the filter of `expose X::*[<expression>]`: the service evaluates
// it with the member as the classified element, so `@T` is the conformance
// `@T` states — an interface usage conforms to `@SysML::PartUsage` — and a
// member the expression rejects is dropped, without its types. A member an
// expression cannot judge is kept, and the macro warns once.
//
// On M::pd's page:
//   sysml-members-list::[]   every owned member, in declaration order, with
//                            its types; no docs, representations, metadata:
//     mass (Real), a*b*+++c (Port), sub (linked, Part), Unnamed (other),
//     wheels (Wheel), front (Wheel, from wheels), spare (Sport), Racing,
//     both (Sport), link (BinaryInterface)
//   ::[filter="@SysML::PartUsage"]     what is a part usage by conformance:
//                                      sub, Unnamed, wheels, front, spare,
//                                      both, link — an interface usage is
//                                      one
//   ::[filter="@SysML::PartDefinition"]  Racing
//   ::[filter="@SysML::AttributeUsage"]  mass
//   ::[filter="@SysML::Usage"]         every usage, the abstract metaclass:
//                                      all but Racing
//   ::[filter="@M::graded"]            the members annotated @graded: front
//                                      (a bare annotation), spare (least =
//                                      3), both (least = 1)
//   ::[filter="@M::tag"]               no member carries tag: the line is
//                                      dropped, no warning
//   ::[filter="@M::graded and M::graded::least > 2"]
//                                      nothing — the gap: the service
//                                      evaluates the feature read as the
//                                      def's default (2), not the
//                                      candidate's annotation binding, so
//                                      spare's 3 is not seen; the real
//                                      filter keeps spare
//   ::[filter="@M::nothing"]           the expression judges no member:
//                                      every member is kept, and one
//                                      warning says the filter could not
//                                      judge any list item
//   ::[filter="1 + 2"]                 not boolean-valued: every member is
//                                      kept, and one warning says what it
//                                      answers (3)
//   ::[adoc, @SysML::AttributeUsage]   filter by the second positional, rep
//                                      by the first: mass, and the rep
//                                      warning (mass has no adoc
//                                      representation)
//   ::pd[filter="@SysML::AttributeUsage"]  on M::leaf's page: mass — the
//                                      target names the element, the filter
//                                      still applies
// On M::leaf's page:
//   ::[]   only leaf's own member: q (pd's members are not leaf's)
// On M::pd::sub's page:
//   ::[]   sub owns only a representation: the line is dropped
// Errors: ::Nothing[] (no element), ::partUsage[] (a kind name is no
// target: the failure says to write filter="@SysML::PartUsage"), ::x[]
// (two elements named x). A filter expression never fails the macro: one
// that cannot be judged keeps every member and warns.
package <MM> M {
    private import ScalarValues::*;
    metadata def tag;
    // graded: how much a member is graded, for the filter cases.
    metadata def graded {
        attribute least : ScalarValues::Integer default 2;
    }
    part def other;
    part def <W> Wheel;
    part def Sport :> Wheel;
    part def pd {
        doc /* pd documentation. */
        rep language "adoc"
            /* Members: */
        attribute mass : Real;
        port 'a*b*+++c';
        part sub {
            rep language "adoc"
                /* sub has a page. */
        }
        part : other;
        part <ws> wheels : Wheel[4];
        part front :> wheels {
            @graded;
        }
        part spare : Sport {
            @graded {
                least = 3;
            }
        }
        part def Racing :> Sport;
        part both : Wheel, Sport {
            @graded {
                least = 1;
            }
        }
        interface link connect 'a*b*+++c' to 'a*b*+++c';
    }
    part leaf : pd {
        @tag;
        port q;
    }
    part def Car :> pd {
        part front :>> front;
    }
    part def A { part x; }
    part def B { part x; }
}
