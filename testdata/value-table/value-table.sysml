// Fixture for the block macro sysml-value-table::[<element>][], which shows
// the attributes of the element the target names (the page's element
// without one) in a table, one row of name and value each. // notes give
// the expected rows.
//
// The table lists the element's own attributes first, then those it
// inherits through its general types, nearest first, each once: a
// redefinition replaces the attribute it redefines, transitively (custom's
// mass redefines Pump's, which redefines Base's, so there is one mass row).
// Values are read with the element as subject, as sysml-value reads one: a
// quantity with its unit, a string without quotes, an enumeration literal
// as written, a composite value as "[composite]" with a warning, no value
// as "(no value)".
//
// On VT/Pump's page:
//   sysml-value-table::[]
//     mass = 7.5 kg, flowRate = 2.5, label = P-1, ok = true,
//     level = Level::low, size = [composite] (warning),
//     caption = a<b, a*b*+++c = 1, power = 0 W, note = base (linked:
//     note is documented and has a page)
//   ::[filter="@VT::graded"]   flowRate — the attribute annotated @graded
//   ::[filter="@SysML::ReferenceUsage"]  no rows: the line is dropped
//   ::[filter="@VT::nothing"]  every row, and one warning that the filter
//     could not judge any table row (the service cannot evaluate it)
// On VT/Base's page:
//   ::[]   mass = 5 kg, power = 0 W, note = base
// On VT/custom's page (a usage typed by Pump, showing Pump's representation):
//   ::[]   mass = 8 kg, then Pump's own rows except mass, then Base's power
//          and note; one mass row
// On VT/Empty's page:
//   ::[]   no rows: the line is dropped
// On VT/Pump's page, a target names another element:
//   ::Base[]   mass = 5 kg, power = 0 W, note = base
// Errors: ::Nothing[] (no element), ::partUsage[] (a kind name is no
// target), ::x[] (two elements named x).
package <VT> VT {
    private import ScalarValues::*;
    private import SI::*;

    enum def Level {
        low;
        high;
    }

    // An attribute def with attributes of its own: an attribute typed by it
    // and left unset has a composite value.
    attribute def Size {
        attribute width : Real;
        attribute height : Real;
    }

    metadata def graded {
        attribute least : Integer default 2;
    }

    part def Base {
        attribute mass : ISQ::MassValue default 5 [kg];
        attribute power : ISQ::PowerValue default 0 [W];
        // Documented, so its name links to a page from every page that
        // shows it.
        attribute note : String default "base" {
            rep language "asciidoc"
                /* The base note. */
        }
    }

    part def Pump :> Base {
        rep language "asciidoc"
            /*
            sysml-value-table::[]
            */
        attribute :>> mass default 7.5 [kg];
        attribute flowRate : Real default 2.5 {
            @graded {
                least = 3;
            }
        }
        attribute label : String default "P-1";
        attribute ok : Boolean default true;
        attribute level : Level default Level::low;
        attribute size : Size;
        attribute caption : String default "a<b";
        attribute 'a*b*+++c' : Real default 1;
        // An attribute with no name: shown as Unnamed, without a value (it
        // cannot be evaluated by name) and without a link.
        attribute : Real default 4;
    }

    // A usage: its own mass redefines Pump's, which redefines Base's. The
    // table on its page has one mass row, with its own value.
    part custom : Pump {
        attribute :>> mass = 8 [kg];
    }

    // A documented element with no attributes: the macro line is dropped.
    part def Empty {
        rep language "asciidoc"
            /* Empty: nothing to show. */
    }

    // An unnamed element with an attribute: the attribute cannot be
    // evaluated, since an unnamed element is no expression subject
    // (AGENTS §13, 6); its row shows (no value) and the macro warns.
    part def {
        rep language "asciidoc"
            /* An unnamed part definition. */
        attribute weight : Real default 3;
    }

    // Two elements named x: a plain target x is ambiguous.
    part def A {
        attribute x : Integer default 1;
    }
    part def B {
        attribute x : Integer default 2;
    }
}
