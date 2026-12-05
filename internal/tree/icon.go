// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

package tree

import (
	_ "embed"
	"fmt"
	"regexp"
	"strings"

	"github.com/rolling-robot/sysml-publisher/sysml"
)

// PublisherMetadata is the metadata def an element carries to give its page a
// sidebar icon (SB-7):
//
//	@Publisher { icon = "settings"; iconColor = "#0f62fe"; }
//
// Its attributes are icon, a ligature name of the icon font; iconColor, a
// CSS colour; and iconFontFamily, the CSS font family to show the name in:
// Material Icons by default, the other font the site ships with
// (MaterialSymbolsFont) named to show a Material Symbols glyph, or another
// font's family, unchecked, which the reader's browser must have.
const PublisherMetadata = "Publisher"

// FallbackIcon is shown instead of an icon the model asks for but the icon
// set does not have: the pile of poo, brown on every platform.
const FallbackIcon = "💩"

// The icon fonts the site ships with (SB-7, SB-8). MaterialIconsFont is the
// family an icon is shown in unless its Publisher names another; an icon
// that names MaterialSymbolsFont is shown in Material Symbols, the modern
// set, whose names are not all Material Icons' (brick, for one).
const (
	MaterialIconsFont   = "Material Icons"
	MaterialSymbolsFont = "Material Symbols Outlined"
)

// Icon is an element's sidebar icon, from its Publisher metadata (SB-7).
type Icon struct {
	// Glyph is what the sidebar shows: a ligature name in an icon font, or
	// FallbackIcon for a name the icon set does not have.
	Glyph string
	// Font is the CSS font family Glyph is shown in; "" for the fallback,
	// which no icon font has.
	Font string
	// Color is the icon's CSS colour; "" for the sidebar's.
	Color string
}

// The ligature names each shipped icon font has, one per line, so a name the
// font would draw nothing for is a warning and the fallback instead of a
// blank space (SB-7, SB-8). material-icons.txt is the font's code point list;
// material-symbols.txt is the font's own ligature table, since its names
// exist only there.
//
//go:embed material-icons.txt
var materialIconList string

//go:embed material-symbols.txt
var materialSymbolList string

var materialIconNames = iconNamesOf(materialIconList)
var materialSymbolNames = iconNamesOf(materialSymbolList)

func iconNamesOf(list string) map[string]bool {
	names := map[string]bool{}
	for _, name := range strings.Fields(list) {
		names[name] = true
	}
	return names
}

// shippedIconNames is the ligature names of the icon font font, and whether
// the site ships that font at all. A family the site does not ship — Font
// Awesome, say — is the model's own: its names are not checked, and the
// reader's browser must have it.
func shippedIconNames(font string) (map[string]bool, bool) {
	switch font {
	case MaterialIconsFont:
		return materialIconNames, true
	case MaterialSymbolsFont:
		return materialSymbolNames, true
	}
	return nil, false
}

// ShippedIconFont reports whether the site ships font: an icon font whose
// names are checked, and which goes with the site only when a page shows an
// icon in it (SB-7, SB-8).
func ShippedIconFont(font string) bool {
	_, ok := shippedIconNames(font)
	return ok
}

// resolveIcons gives every page the icon its element's Publisher metadata
// asks for (SB-7).
func (b *builder) resolveIcons() error {
	for _, n := range b.t.Pages {
		icon, err := b.icon(n.ID)
		if err != nil {
			return err
		}
		n.Icon = icon
	}
	return nil
}

// icon is the icon of the nearest Publisher annotation: the element's own,
// else that of the nearest element it specializes (PG-7's walk, breadth
// first). An annotation that binds no icon is passed over, so icon and
// iconColor always come from the same annotation.
func (b *builder) icon(id string) (*Icon, error) {
	visited := map[string]bool{}
	queue := []string{id}
	for len(queue) > 0 {
		cur := queue[0]
		queue = queue[1:]
		if visited[cur] {
			continue
		}
		visited[cur] = true
		if !b.m.Contains(cur) {
			// A standard-library element is not the model's: it carries no
			// annotation of the model's, and reading one makes OpenSysML build
			// its library document's element form, seconds long (§13, 13).
			continue
		}
		icon, err := b.ownIcon(cur)
		if err != nil {
			return nil, err
		}
		if icon != nil {
			return icon, nil
		}
		next, err := b.m.Generals(b.ctx, cur)
		if err != nil {
			return nil, err
		}
		queue = append(queue, next...)
	}
	return nil, nil
}

// ownIcon is the icon the element's own Publisher annotation asks for, nil
// when it carries none or the annotation binds no icon. It is read once per
// element, so a warning about the annotation is reported once, naming the
// element that carries it (MC-19).
func (b *builder) ownIcon(id string) (*Icon, error) {
	if icon, ok := b.icons[id]; ok {
		return icon, nil
	}
	vals, ok, err := b.m.Metadata(b.ctx, id, PublisherMetadata)
	if err != nil {
		return nil, err
	}
	var icon *Icon
	if ok {
		name, err := b.m.QualifiedName(b.ctx, id)
		if err != nil {
			return nil, err
		}
		if icon, err = b.iconOf(name, vals); err != nil {
			return nil, err
		}
	}
	b.icons[id] = icon
	return icon, nil
}

// iconOf is the icon a Publisher annotation binds: its icon attribute, in
// its iconFontFamily and iconColor. A value that is no use is a warning and
// the default, never an error (MC-19).
func (b *builder) iconOf(qualifiedName string, vals map[string]sysml.Binding) (*Icon, error) {
	icon, ok := vals["icon"]
	if !ok {
		return nil, nil
	}
	name := strings.TrimSpace(icon.Text)
	if name == "" && icon.String {
		return nil, nil // an empty icon asks for none
	}
	font := MaterialIconsFont
	if f, ok := vals["iconFontFamily"]; ok && f.String {
		if v := strings.TrimSpace(f.Text); v != "" {
			switch {
			case !cssFontFamily(v):
				b.warnIcon(qualifiedName, fmt.Sprintf(
					"iconFontFamily %q is not a font family name; using %q", v, MaterialIconsFont))
			case v != MaterialIconsFont:
				font = v
			}
		}
	}
	if !icon.String || name == "" {
		b.warnIcon(qualifiedName, "icon is not a string literal; showing "+FallbackIcon)
		return &Icon{Glyph: FallbackIcon}, nil
	}
	if names, shipped := shippedIconNames(font); shipped && !names[name] {
		b.warnIcon(qualifiedName, fmt.Sprintf(
			"icon %q is not a %s name; showing %s", name, font, FallbackIcon))
		return &Icon{Glyph: FallbackIcon}, nil
	}
	color := ""
	if c, ok := vals["iconColor"]; ok && c.String {
		if v := strings.TrimSpace(c.Text); v != "" {
			if cssColor(v) {
				color = v
			} else {
				b.warnIcon(qualifiedName, fmt.Sprintf(
					"iconColor %q is not a CSS colour; using the sidebar's", v))
			}
		}
	}
	return &Icon{Glyph: name, Font: font, Color: color}, nil
}

func (b *builder) warnIcon(qualifiedName, message string) {
	b.t.Warnings = append(b.t.Warnings, fmt.Sprintf("%s: %s", qualifiedName, message))
}

// cssFontFamilyRx is the grammar of an icon font family: what font names are
// made of, and nothing that could leave the CSS declaration it is written
// into (no semicolon, colon, brace, function or backslash).
var cssFontFamilyRx = regexp.MustCompile(`^[A-Za-z0-9 ,'_ -]+$`)

// cssColorRx is the grammar of an icon colour: a hex colour, a colour
// keyword, or an rgb()/hsl() form, none of which can leave its declaration.
var cssColorRx = regexp.MustCompile(`^(#[0-9A-Fa-f]+|[A-Za-z]+|(?:rgb|rgba|hsl|hsla)\([0-9A-Za-z.,% -]+\))$`)

// cssFontFamily reports whether s may be written as the icon's font family.
func cssFontFamily(s string) bool { return cssFontFamilyRx.MatchString(s) }

// cssColor reports whether s may be written as the icon's colour.
func cssColor(s string) bool {
	if !cssColorRx.MatchString(s) {
		return false
	}
	if strings.HasPrefix(s, "#") {
		switch len(s) - 1 {
		case 3, 4, 6, 8: // #rgb, #rgba, #rrggbb, #rrggbbaa
			return true
		}
		return false
	}
	return true
}
