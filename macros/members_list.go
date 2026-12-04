// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

package macros

import (
	"errors"
	"fmt"
	"html"
	"strings"

	asciidoctor "github.com/rolling-robot/asciidoctorg"
)

// MembersList is the block macro sysml-members-list::[<element>][],
// replaced by a bullet list of the owned members of the element the target
// names (MC-12), the page's element without one. The filter attribute keeps
// only the members typed by, subclassing or subsetting the element it names,
// or of the element kind it names.
const MembersList = "sysml-members-list"

// MembersListRole is the role of the list, for styling.
const MembersListRole = "sysml-members-list"

func registerMembersList(g *asciidoctor.ExtensionGroup, e *env) {
	block(g, e, MembersList, &asciidoctor.MacroOptions{PositionalAttributes: []string{"rep", "filter"}}, membersWritten,
		func(c call[asciidoctor.StructuralNode]) (asciidoctor.StructuralNode, error) {
			n := c.page
			id := n.id
			if c.target != "" {
				var err error
				if id, err = membersElement(c.target, n, e); err != nil {
					return nil, err
				}
			}
			all, err := members(e, id)
			if err != nil {
				return nil, err
			}
			members := all
			withTypes := true
			if filter := memberFilter(c.attrs); filter != "" {
				keep, err := membersFilter(filter, n, e)
				if err != nil {
					return nil, err
				}
				withTypes = false
				members = nil
				for _, m := range all {
					ok, err := keep(m)
					if err != nil {
						return nil, err
					}
					if ok {
						members = append(members, m)
					}
				}
			}
			if len(members) == 0 {
				return nil, nil // nothing to list; the macro line is dropped
			}
			rep := repOf(c.attrs)
			list, err := asciidoctor.CreateList(c.parent, "ulist", asciidoctor.Attributes{"role": MembersListRole})
			if err != nil {
				return nil, err
			}
			for _, m := range members {
				var text string
				if rep.enabled() {
					if text, err = rep.text(e, m.id); err != nil {
						return nil, err
					}
					if text == "" {
						rep.missed()
					}
				}
				if text == "" {
					if text, err = memberText(c.parent, n, m, e, withTypes); err != nil {
						return nil, err
					}
				}
				item, err := asciidoctor.CreateListItem(list, text)
				if err != nil {
					return nil, err
				}
				list.AddItem(item)
			}
			if msg := rep.warning(); msg != "" {
				e.warn(Warning{Page: n.qualifiedName, Macro: c.macro, Message: msg})
			}
			return list, nil
		})
}

// member is an owned member as sysml-members-list shows it.
type member struct {
	id        string
	name      string // its name, or sysml.UnnamedName
	metaclass string // PartUsage, AttributeUsage, ...
	// types are the names of its types (part w : Wheel gives Wheel), in
	// declaration order, including those a usage gets through what it
	// subsets or redefines; none for a definition or an untyped usage.
	types []string
}

// notMembers are the metaclasses of owned members that sysml-members-list
// leaves out (MC-12): annotations, which annotate the owner rather than make
// it up, and multiplicities, which are part of the owner's declaration
// (OpenSysML gives every usage one, its implicit [1..1] included).
var notMembers = map[string]bool{
	"Comment": true, "Documentation": true, "TextualRepresentation": true,
	"MetadataUsage": true, "MetadataFeature": true,
	"Multiplicity": true, "MultiplicityRange": true,
}

// members are the owned members of element id, in declaration order,
// other than annotations and multiplicities.
func members(e *env, id string) ([]member, error) {
	owned, err := e.m.Members(e.ctx, id)
	if err != nil {
		return nil, err
	}
	var out []member
	for _, r := range owned {
		if notMembers[r.Metaclass] {
			continue
		}
		name, err := e.names.name(r.ID)
		if err != nil {
			return nil, err
		}
		types, err := e.m.Types(e.ctx, r.ID)
		if err != nil {
			return nil, err
		}
		var typeNames []string
		for _, typ := range types {
			tn := typ.Name() // from the qualified name: library types need no read
			if tn == "" {
				if tn, err = e.m.Name(e.ctx, typ.ID); err != nil {
					return nil, err
				}
			}
			if tn != "" {
				typeNames = append(typeNames, tn)
			}
		}
		out = append(out, member{id: r.ID, name: name, metaclass: r.Metaclass, types: typeNames})
	}
	return out, nil
}

// membersElement is the element whose members sysml-members-list shows:
// the target names an element (MC-15). A kind name is no target: kinds
// belong in the filter attribute.
func membersElement(target string, n element, e *env) (string, error) {
	r, err := e.names.resolve(target, n, nil)
	if err == nil {
		return r.ID, nil
	}
	if errors.Is(err, errNoSuchName) {
		kinds, kerr := e.kinds()
		if kerr != nil {
			return "", kerr
		}
		if _, ok := kinds.lookup(target); ok {
			return "", fmt.Errorf("the model has no element named %q; %s is an element kind; to list the members of a kind, write filter=%s", target, target, target)
		}
	}
	return "", err
}

// memberFilter is the macro call's filter attribute, trimmed; "" when the
// macro has none.
func memberFilter(attrs map[string]any) string {
	f, _ := attrs["filter"].(string)
	return strings.TrimSpace(f)
}

// memberText is a list item's AsciiDoc: the member's name, linked to its
// page when it has one, and its types in parentheses when withTypes is set
// and it has any: mass (Real).
func memberText(parent asciidoctor.Node, page element, m member, e *env, withTypes bool) (string, error) {
	text, err := e.linkTo(parent, page.id, m.id, html.EscapeString(m.name))
	if err != nil {
		return "", err
	}
	if withTypes && len(m.types) > 0 {
		text += " (" + html.EscapeString(strings.Join(m.types, ", ")) + ")"
	}
	return passthrough(text), nil
}

// membersFilter is which members the filter keeps: those typed by,
// subclassing or subsetting the element it names, or of the element kind
// it names.
func membersFilter(filter string, n element, e *env) (func(member) (bool, error), error) {
	general, err := e.names.resolve(filter, n, nil)
	if err == nil {
		return func(m member) (bool, error) { return e.m.Specializes(e.ctx, m.id, general.ID) }, nil
	}
	if !errors.Is(err, errNoSuchName) {
		return nil, err // ambiguous: not read as a kind
	}
	kinds, err := e.kinds()
	if err != nil {
		return nil, err
	}
	kind, ok := kinds.lookup(filter)
	if !ok {
		return nil, fmt.Errorf("the model has no element named %q, and it is no element kind (such as partUsage)", filter)
	}
	return func(m member) (bool, error) { return m.metaclass == kind, nil }, nil
}

// membersWritten is the written form of sysml-members-list: the macro as
// written, the rep attribute named-style like the other macros with more
// attributes than one, and the filter with it.
func membersWritten(name, sep, target string, attrs map[string]any) string {
	attrsText := ""
	if language := repAttr(attrs); language != "" {
		attrsText = "[rep=" + language
		if f := memberFilter(attrs); f != "" {
			attrsText += ", filter=" + f
		}
		attrsText += "]"
	} else if f := memberFilter(attrs); f != "" {
		attrsText = "[filter=" + f + "]"
	}
	if attrsText == "" {
		attrsText = "[]"
	}
	return name + sep + target + attrsText
}
