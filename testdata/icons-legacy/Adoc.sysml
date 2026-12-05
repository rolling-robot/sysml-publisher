/* The Publisher metadata (SB-7), a copy of the one the Adoc library
 * declares, so this fixture does not need the whole library. */
library package Adoc {
	private import ScalarValues::*;

	metadata def Publisher {
		attribute icon : String;
		attribute iconColor : String;
		attribute iconFontFamily : String;
	}
}
