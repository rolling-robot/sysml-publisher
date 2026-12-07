// sysml-rep:[<element>][<language>] (MC-16): the body of an element's
// textual representation in a language — its own, or the nearest one it
// inherits — read as inline AsciiDoc.
//
// On R::Engine's page:
//   sysml-rep:[python]         power = torque * speed
//   sysml-rep:["python"]       the same (the language may be quoted)
//   sysml-rep:[LATEX]          both latex representations, any letter case,
//                              joined in declaration order
//   sysml-rep:[md]             read as AsciiDoc: <strong>bold</strong> and
//                              <em>em</em> and a &lt; b
//   sysml-rep:[sayname]        the sysml-name inside runs and names the
//                              body's element: Named: Engine
//   sysml-rep:Other[ocl]       another element, which has no page; the <
//                              and > escaped as source:
//                              self.mass &gt; 0 and a &lt; b
//   sysml-rep:R::Other[OCL]    the same, by qualified name
// On R::e's page (e : Engine):
//   sysml-rep:[python]         e owns none, so the nearest inherited one,
//                              Engine's: power = torque * speed
//   sysml-rep:[LATEX]          both of Engine's latex representations
//   sysml-rep:[sayname]        the sysml-name inside names the element the
//                              body is shown for, e: Named: e
//   sysml-rep:E[python]        Engine by its short name: power = torque * speed
//   sysml-rep:E[sayname]       the sysml-name inside names the body's
//                              element, Engine, not this page's e:
//                              Named: Engine
// On R::Engine's page (m : MidRep :> BaseRep, n : NearRep :> BaseRep):
//   sysml-rep:m[chain]         mid — the nearest inherited one, not base
//   sysml-rep:n[chain]         base — NearRep has no chain, so the walk
//                              reaches BaseRep
// Errors: sysml-rep:Other[] (no language), sysml-rep:Nothing[ocl],
//   sysml-rep:[ocl] on R::e (no representation own or inherited).
//
// sysml-rep::[<element>][<language>] (MC-27): the same representations,
// each parsed as AsciiDoc into an open block of role sysml-rep.
//
// On R::Manual's page:
//   sysml-rep::[adoc]      both adoc representations in order, parsed: the
//                          paragraph "The torque is Manual's own." —
//                          sysml-name:[] inside describes the body's
//                          element, Manual, unlinked on its own page —
//                          the list first, second, then "Another
//                          paragraph."; the "a < b" is escaped as text
//   sysml-rep::["adoc"]    the same (the language may be quoted)
// On R::Engine's page:
//   sysml-rep::Manual[adoc]   Manual's representations; the sysml-name
//                             inside describes the body's element, so
//                             "The torque is Manual's own." unlinked
// On R::e's page:
//   sysml-rep::[adoc]      Engine's adoc body, the nearest inherited one,
//                          parsed; the sysml-rep:[md] inside shows Engine's
//                          md body for e: "The engine. Marked: bold and em
//                          and a < b."
// Errors: sysml-rep::Engine[] (no language), sysml-rep::Engine[ocl]
// (no representation own or inherited), sysml-rep::Nothing[adoc].
// sysml-doc::Other[] on any page: Other's doc, parsed; the sysml-name
// inside describes the element the docs belong to, Other: Named: Other.
package R {
    part def <E> Engine {
        rep language "adoc"
            /*
            The engine. Marked: sysml-rep:[md].
            */
        rep language "python"
            /* power = torque * speed */
        rep language "latex"
            /* P = \tau \omega */
        rep language "LaTeX"
            /* \omega = 2 \pi n */
        rep language "md"
            /* *bold* and _em_ and a < b */
        rep language "sayname"
            /* Named: sysml-name:[] */
    }
    part e : Engine;

    // The nearest inherited representation: m reaches MidRep before
    // BaseRep, n finds NearRep without a "chain" and walks on to BaseRep.
    part def BaseRep {
        rep language "chain"
            /* base */
    }
    part def MidRep :> BaseRep {
        rep language "chain"
            /* mid */
    }
    part def NearRep :> BaseRep {
        rep language "other"
            /* other */
    }
    part m : MidRep;
    part n : NearRep;

    part def Other {
        rep language "ocl"
            /* self.mass > 0 and a < b */
        doc /* Named: sysml-name:[] */
    }
    part def Manual {
        rep language "adoc"
            /*
            The torque is sysml-name:[]'s own, a < b.

            - first
            - second
            */
        rep language "adoc"
            /* Another paragraph. */
        rep language "python"
            /* torque = 9.8 */
    }
}
