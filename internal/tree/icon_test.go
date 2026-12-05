// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

package tree

import (
	"reflect"
	"testing"
)

// The sidebar icon comes from the element's Publisher metadata: its own,
// else the nearest one it specializes; icon and iconColor from the same
// annotation; a name the icon set has not, or a value that is no use, the
// fallback glyph (SB-7).
func TestIcons(t *testing.T) {
	tr := build(t, "icons")
	cases := []struct {
		page string
		want *Icon
	}{
		// The element's own annotation.
		{"Icons/Wheel", &Icon{Glyph: "settings", Font: MaterialIconsFont, Color: "#0f62fe"}},
		{"Icons/spare", &Icon{Glyph: "home", Font: MaterialIconsFont}},
		// Inherited over the type.
		{"Icons/front", &Icon{Glyph: "settings", Font: MaterialIconsFont, Color: "#0f62fe"}},
		// The nearest annotation wins over a farther one.
		{"Icons/Sport", &Icon{Glyph: "sports_motorsports", Font: MaterialIconsFont}},
		{"Icons/rear", &Icon{Glyph: "sports_motorsports", Font: MaterialIconsFont}},
		// An annotation that binds no icon is passed over, its colour too.
		{"Icons/colored", &Icon{Glyph: "settings", Font: MaterialIconsFont, Color: "#0f62fe"}},
		{"Icons/prefixed", &Icon{Glyph: "settings", Font: MaterialIconsFont, Color: "#0f62fe"}},
		// A name the icon set has not: the fallback glyph, no icon font.
		{"Icons/broken", &Icon{Glyph: FallbackIcon}},
		{"Icons/bad2", &Icon{Glyph: FallbackIcon}},
		// Another icon font: the name is the font's own, unchecked.
		{"Icons/custom", &Icon{Glyph: "fa-house", Font: "Font Awesome 6 Free"}},
		// A colour that is no CSS colour: the icon stays, the colour does not.
		{"Icons/badcolor", &Icon{Glyph: "folder", Font: MaterialIconsFont}},
		// A value that is no string literal: the fallback glyph.
		{"Icons/notstring", &Icon{Glyph: FallbackIcon}},
		// An icon is not only for parts.
		{"Icons/Tools", &Icon{Glyph: "construction", Font: MaterialIconsFont}},
		// A Material Symbols name, in the family the site ships for it.
		{"Icons/Building", &Icon{Glyph: "brick", Font: MaterialSymbolsFont, Color: "#0f62fe"}},
		// The same name in the default font: Material Icons has no brick.
		{"Icons/BrickDefault", &Icon{Glyph: FallbackIcon}},
		// A name neither shipped font has.
		{"Icons/SymbolsBad", &Icon{Glyph: FallbackIcon}},
		// A page without a Publisher: no icon.
		{"Icons", nil},
		// A page typed by a standard-library element: no icon, and the walk
		// does not read the library.
		{"Icons/gadget", nil},
	}
	for _, c := range cases {
		t.Run(c.page, func(t *testing.T) {
			got := page(t, tr, c.page).Icon
			if c.want == nil {
				if got != nil {
					t.Fatalf("icon = %+v, want none", *got)
				}
				return
			}
			if got == nil || !reflect.DeepEqual(*got, *c.want) {
				t.Fatalf("icon = %+v, want %+v", got, *c.want)
			}
		})
	}
}

// A bad icon value is a warning naming the element that carries the
// annotation, once however many pages show it (MC-19), never an error.
func TestIconWarnings(t *testing.T) {
	tr := build(t, "icons")
	want := []string{
		`Icons::broken: icon "sprocket" is not a Material Icons name; showing 💩`,
		`Icons::badcolor: iconColor "not a colour" is not a CSS colour; using the sidebar's`,
		`Icons::notstring: icon is not a string literal; showing 💩`,
		`Icons::Bad: icon "nope" is not a Material Icons name; showing 💩`,
		`Icons::BrickDefault: icon "brick" is not a Material Icons name; showing 💩`,
		`Icons::SymbolsBad: icon "sprocket" is not a Material Symbols Outlined name; showing 💩`,
	}
	if !reflect.DeepEqual(tr.Warnings, want) {
		t.Errorf("warnings =\n%v\nwant\n%v", tr.Warnings, want)
	}
}

// The Adoc library's skeletons each carry a Publisher, so every #adoc
// element and every element typed by a skeleton shows its kind's icon: one
// annotation per kind in the library serves the whole model, however far it
// is.
func TestIconsFromTheAdocLibrary(t *testing.T) {
	tr := build(t, "adoc")
	cases := []struct {
		page string
		want Icon
	}{
		// #adoc part p, annotated through the keyword.
		{"Model/p", Icon{Glyph: "brick", Font: MaterialSymbolsFont}},
		// part unannotated : AdocPart, annotated through its typing.
		{"Model/unannotated", Icon{Glyph: "brick", Font: MaterialSymbolsFont}},
		{"Model/a", Icon{Glyph: "label_important", Font: MaterialIconsFont}},
		{"Model/r", Icon{Glyph: "checklist", Font: MaterialIconsFont}},
		{"Model/sys/i", Icon{Glyph: "settings_ethernet", Font: MaterialIconsFont}},
	}
	for _, c := range cases {
		t.Run(c.page, func(t *testing.T) {
			if got := page(t, tr, c.page).Icon; got == nil || *got != c.want {
				t.Errorf("icon = %+v, want %+v", got, c.want)
			}
		})
	}
	// A page that no skeleton gives content to: no icon from the library.
	t.Run("Model/sys", func(t *testing.T) {
		if got := page(t, tr, "Model/sys").Icon; got != nil {
			t.Errorf("icon = %+v, want none", *got)
		}
	})
}

// The names each shipped font has come from the font itself, so a name that
// passes is a name the font draws; a family the site does not ship is
// unchecked (SB-7, SB-8).
func TestIconNameLists(t *testing.T) {
	cases := []struct {
		font, name string
		has        bool
	}{
		{MaterialIconsFont, "settings", true},
		{MaterialIconsFont, "brick", false},
		{MaterialSymbolsFont, "settings", true},
		{MaterialSymbolsFont, "brick", true},
		{MaterialSymbolsFont, "sprocket", false},
	}
	for _, c := range cases {
		t.Run(c.font+" "+c.name, func(t *testing.T) {
			names, shipped := shippedIconNames(c.font)
			if !shipped {
				t.Fatalf("%q is not a shipped font", c.font)
			}
			if got := names[c.name]; got != c.has {
				t.Errorf("names[%q] = %v, want %v", c.name, got, c.has)
			}
		})
	}
	for _, font := range []string{"", "Font Awesome 6 Free"} {
		t.Run("unshipped "+font, func(t *testing.T) {
			if ShippedIconFont(font) {
				t.Errorf("ShippedIconFont(%q) = true, want false", font)
			}
			if names, shipped := shippedIconNames(font); shipped || names != nil {
				t.Errorf("shippedIconNames(%q) = %v, %v; want nil, false", font, names, shipped)
			}
		})
	}
}

// The colour and font family an icon is written with are checked: what CSS
// colour and font-family names are made of passes, anything that could leave
// its declaration does not (SB-7, SB-8).
func TestIconCSSValues(t *testing.T) {
	colours := []struct {
		value string
		ok    bool
	}{
		{"#0f62fe", true}, {"#fff", true}, {"#abcd", true}, {"#aabbccdd", true},
		{"rebeccapurple", true}, {"currentColor", true},
		{"rgb(15, 98, 254)", true}, {"hsl(210, 100%, 50%)", true},
		{"", false}, {"#", false}, {"#12345", false}, {"#1234567", false},
		{"red; background: url(x)", false}, {"rgb(1;2)", false},
		{"var(--colour)", false}, {"url(x)", false},
	}
	for _, c := range colours {
		t.Run("colour "+c.value, func(t *testing.T) {
			if got := cssColor(c.value); got != c.ok {
				t.Errorf("cssColor(%q) = %v, want %v", c.value, got, c.ok)
			}
		})
	}
	fonts := []struct {
		value string
		ok    bool
	}{
		{"Material Icons", true}, {"Font Awesome 6 Free", true},
		{"'Noto Emoji'", true}, {"Segoe UI, sans-serif", true},
		{"", false}, {`"Material Icons"`, false},
		{"Material Icons; color: red", false}, {"url(x)", false},
		{`Font\Awesome`, false},
	}
	for _, c := range fonts {
		t.Run("font "+c.value, func(t *testing.T) {
			if got := cssFontFamily(c.value); got != c.ok {
				t.Errorf("cssFontFamily(%q) = %v, want %v", c.value, got, c.ok)
			}
		})
	}
}
