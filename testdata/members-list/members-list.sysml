// sysml-members-list (MC-12). Expected lists, as "name (types)" items; the
// types are the API's type of the member, which folds a written type
// specialized by another written one (Sport :> Wheel):
//
// The target names the element whose members are shown, the page's element
// without one. The filter attribute (also the second positional, after rep)
// keeps only the members typed by, subclassing or subsetting the element it
// names, or of the element kind it names; a filter drops the types.
//
// On M::pd's page:
//   sysml-members-list::[]   every owned member, in declaration order, with
//                            its types; no docs, representations, metadata:
//     mass (Real), a*b*+++c (Port), sub (linked, Part), Unnamed (other),
//     wheels (Wheel), front (Wheel, from wheels), spare (Sport), Racing,
//     both (Sport), link (BinaryInterface)
//   ::[filter=Wheel]   members typed by, subclassing or subsetting Wheel, at
//                      any depth, without types: wheels (: Wheel), front
//                      (:> wheels, which is : Wheel), spare (: Sport,
//                      Sport :> Wheel), Racing (Racing :> Sport :> Wheel),
//                      both (: Wheel, Sport)
//   ::[filter=M::Sport]        by qualified name: spare, Racing, both
//   ::[filter=other]           typed only: Unnamed (part : other)
//   ::[filter=wheels]          relative to pd (M::pd::wheels): front
//   ::[filter=sub]             nothing specializes sub: the line is dropped
//   ::[filter=ScalarValues::Real]  a library element: mass (: Real)
//   ::pd[filter=Wheel]         members of pd, filtered: as ::[filter=Wheel]
//   Short names, in every segment and every lookup:
//   ::[filter=W]               Wheel's short name: as ::[filter=Wheel]
//   ::[filter=MM::W]           both segments short: as ::[filter=M::Wheel]
//   ::[filter=ws]              relative, short: M::pd::wheels: front
//   ::[filter=pd::ws]          relative from M, short last segment: front
//   Element kinds (any letter case, exact metaclass: an interface is no
//   PartUsage here):
//   ::[filter=partUsage]       sub, Unnamed, wheels, front, spare, both
//   ::[filter=InterfaceUsage]  link
//   ::[filter=attributeusage]  mass
//   ::[filter=ActionUsage]     a kind pd has no member of: the line is
//                              dropped
// On M::leaf's page:
//   ::[]   only leaf's own member: q (pd's members are not leaf's)
// On M::pd::sub's page:
//   ::[]   sub owns only a representation: the line is dropped
// On M::Car's page:
//   ::[filter=front]   relative to Car (M::Car::front, a redefinition of
//                      pd's front): nothing specializes it
//   ::[filter=wheels]  not a name inside Car: the plain name, unique in the
//                      model, gives M::pd::wheels; Car's own member front
//                      redefines pd::front, which subsets it: front
// Errors: ::Nothing[] (no element; a kind name is no target), ::x[] (two
// elements named x), ::[filter=Nothing] (no element or kind),
// ::[filter=x] (two elements named x; not read as a kind).
package <MM> M {
    private import ScalarValues::*;
    metadata def tag;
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
        part front :> wheels;
        part spare : Sport;
        part def Racing :> Sport;
        part both : Wheel, Sport;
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
