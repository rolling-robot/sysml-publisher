// Fixture for the sidebar icon (SB-7): the @Publisher metadata's icon,
// iconColor and iconFontFamily, own and inherited, valid and invalid. The
// notes give the expected sidebar icon of each page.
package Icons {
	private import Adoc::*;
	private import ScalarValues::*;
	private import Parts::*;

	// The page's own annotation: settings, #0f62fe.
	part def Wheel {
		@Publisher { icon = "settings"; iconColor = "#0f62fe"; }
		rep language "asciidoc" /* = Wheels */
	}

	// No annotation: Wheel's icon, inherited over its type.
	part front : Wheel;

	// The nearest annotation wins: sports_motorsports, the sidebar's colour.
	part def Sport :> Wheel {
		@Publisher { icon = "sports_motorsports"; }
		rep language "asciidoc" /* = Sports */
	}

	// Sport's icon, not Wheel's: the nearest annotation wins over a farther
	// one.
	part rear : Sport;

	// An element's own annotation wins over an inherited one: home.
	part spare : Wheel {
		@Publisher { icon = "home"; }
	}

	// An annotation that binds no icon is passed over, and so is its colour:
	// Wheel's settings, #0f62fe.
	part colored : Wheel {
		@Publisher { iconColor = "#fff"; }
	}

	// The prefix form binds nothing, so it is passed over too: Wheel's icon.
	#Publisher part prefixed : Wheel;

	// A name Material Icons does not have: the fallback glyph, and a warning
	// naming Icons::broken.
	part broken : Wheel {
		@Publisher { icon = "sprocket"; }
	}

	// A name another icon font has: shown unchecked, in that family.
	part custom : Wheel {
		@Publisher { icon = "fa-house"; iconFontFamily = "Font Awesome 6 Free"; }
	}

	// A colour that is no CSS colour: the icon stays, the sidebar's colour
	// does, and a warning names Icons::badcolor.
	part badcolor : Wheel {
		@Publisher { icon = "folder"; iconColor = "not a colour"; }
	}

	// An icon that is no string literal: the fallback glyph, and a warning.
	part notstring : Wheel {
		@Publisher { icon = if true ? "home" else "settings"; }
	}

	// The first bad annotation warns once (naming Icons::bad), on the page
	// that inherits it too: both show the fallback glyph.
	part def Bad {
		@Publisher { icon = "nope"; }
		rep language "asciidoc" /* = Bad */
	}
	part bad2 : Bad;

	// An icon is not only for parts: a package carries one too.
	package Tools {
		@Publisher { icon = "construction"; }
		rep language "asciidoc" /* = Tools */
	}

	// A part typed by a standard-library element: the walk stops at the
	// library, which carries no annotation of the model's, and reads none of
	// it.
	part gadget : Part {
		rep language "asciidoc" /* = Gadget */
	}

	// A Material Symbols name in the family the site ships for it: brick,
	// #0f62fe.
	part def Building {
		@Publisher { icon = "brick"; iconColor = "#0f62fe"; iconFontFamily = "Material Symbols Outlined"; }
		rep language "asciidoc" /* = Buildings */
	}

	// The same name in the default font: Material Icons has no brick, so the
	// fallback glyph, and a warning naming Icons::BrickDefault.
	part def BrickDefault {
		@Publisher { icon = "brick"; }
		rep language "asciidoc" /* = Brick Default */
	}

	// A name Material Symbols Outlined does not have either: the fallback
	// glyph, and a warning naming Icons::SymbolsBad.
	part def SymbolsBad {
		@Publisher { icon = "sprocket"; iconFontFamily = "Material Symbols Outlined"; }
		rep language "asciidoc" /* = Symbols Bad */
	}
}
