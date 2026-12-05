// Fixture for a site whose icons are all in the default font (SB-7): it
// carries Material Icons, and not Material Symbols (SB-8).
package Legacy {
	private import Adoc::*;

	// The page's own annotation, in Material Icons.
	part def Gauge {
		@Publisher { icon = "speed"; }
		rep language "asciidoc" /* = Gauges */
	}
}
