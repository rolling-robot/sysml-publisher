// Asciidoctor's own messages (CLI-6): each is a log record with the page's
// element and the model line it is about, not a raw line on stderr.
//
// pd's representation skips section levels, so Asciidoctor warns "section
// title out of sequence" about its line 3 (the ==== line, line 18 of this
// file). It is shown on the pages of pd and of u : pd: one record each.
//
// The other representation carries a line referencing a missing attribute
// with attribute-missing drop-line, so Asciidoctor logs "dropping line
// containing reference to missing attribute" — logged in block form, whose
// text a logger that does not take the block loses (the empty "asciidoc: "
// records bug).
//
// Expected, in page order (pd is declared before drop):
//   WARN asciidoc: section title out of sequence: expected level 1, got level 3
//        element=M::pd location=<this file>:18
//   the same with element=M::u
//   INFO asciidoc: dropping line containing reference to missing attribute: no-such-attribute
//        element=M::drop (no location: the message carries no source_location)
package M {
    part def pd {
        rep language "adoc"
            /*
            Intro.

            ==== Skipped levels
            */
    }
    part u : pd;

    part def drop {
        rep language "adoc"
            /*
            :attribute-missing: drop-line

            See {no-such-attribute} here.
            */
    }
}
