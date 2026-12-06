// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

package macros

import (
	"errors"
	"fmt"
	"html"
	"strings"

	"github.com/Open-MBEE/OpenSysML/client/opensysml"
	asciidoctor "github.com/rolling-robot/asciidoctorg"
)

// MemberList is the block macro sysml-member-list::[<element>][],
// replaced by a bullet list of the owned members of the element the target
// names (MC-12), the page's element without one. The filter attribute names
// a SysML v2 element-filter expression, read as expose reads one
// (`expose X::*[<expression>]`), which keeps only the members it admits.
const MemberList = "sysml-member-list"

// MemberListRole is the role of the list, for styling.
const MemberListRole = "sysml-member-list"

func registerMemberList(g *asciidoctor.ExtensionGroup, e *env) {
	block(g, e, MemberList, &asciidoctor.MacroOptions{PositionalAttributes: []string{"rep", "filter"}}, membersWritten,
		func(c call[asciidoctor.StructuralNode]) (asciidoctor.StructuralNode, error) {
			n := c.element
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
			var judge *filterJudge
			if expr := memberFilter(c.attrs); expr != "" {
				judge = e.newFilterJudge(expr, "list item", "list items")
				members = nil
				for _, m := range all {
					ok, err := judge.admits(m.id)
					if err != nil {
						return nil, err
					}
					if ok {
						members = append(members, m)
					}
				}
				withTypes = false
			}
			if len(members) == 0 {
				return nil, nil // nothing to list; the macro line is dropped
			}
			rep := repOf(c.attrs)
			list, err := asciidoctor.CreateList(c.parent, "ulist", asciidoctor.Attributes{"role": MemberListRole})
			if err != nil {
				return nil, err
			}
			for _, m := range members {
				var text string
				fromRep := false
				if rep.enabled() {
					if text, err = rep.text(e, m.id); err != nil {
						return nil, err
					}
					if text != "" {
						fromRep = true
					} else {
						rep.missed()
					}
				}
				if text == "" {
					if text, err = memberText(c.parent, c.page, m, e, withTypes); err != nil {
						return nil, err
					}
				}
				item, err := addItem(list, m.id, text, fromRep)
				if err != nil {
					return nil, err
				}
				list.AddItem(item)
			}
			if msg := rep.warning(); msg != "" {
				e.warn(Warning{Page: c.page.qualifiedName, Macro: c.macro, Message: msg})
			}
			if msg := judge.warning(); msg != "" {
				e.warn(Warning{Page: n.qualifiedName, Macro: c.macro, Message: msg})
			}
			return list, nil
		})
}

// member is an owned member as sysml-member-list shows it.
type member struct {
	id        string
	name      string // its name, or sysml.UnnamedName
	metaclass string // PartUsage, AttributeUsage, ...
	// types are the names of its types (part w : Wheel gives Wheel), in
	// declaration order, including those a usage gets through what it
	// subsets or redefines; none for a definition or an untyped usage.
	types []string
}

// notMembers are the metaclasses of owned members that sysml-member-list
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

// membersElement is the element whose members sysml-member-list shows:
// the target names an element (MC-15). A kind name is no target: kinds are
// selected with a filter expression.
func membersElement(target string, n element, e *env) (string, error) {
	return targetElement(target, n, e, func(kind string) string {
		return fmt.Sprintf("to select the members of a kind, write filter=\"@SysML::%s\"", kind)
	})
}

// targetElement is the element a macro's target names (MC-15); a kind name
// is no target, and kindHint says what the reader can write instead.
func targetElement(target string, n element, e *env, kindHint func(string) string) (string, error) {
	r, err := e.names.resolve(target, n, nil)
	if err == nil {
		return r.ID, nil
	}
	if errors.Is(err, errNoSuchName) {
		kinds, kerr := e.kinds()
		if kerr != nil {
			return "", kerr
		}
		if kind, ok := kinds.lookup(target); ok {
			return "", fmt.Errorf("the model has no element named %q; %s is an element kind; %s", target, target, kindHint(kind))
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

// filterJudge is a filter expression judged per member, the way expose
// admits the filter of an import (`expose X::*[<expression>]`, MC-12): the
// service evaluates the expression with the member as the classified
// element, through the same code a filter condition runs, so `@T` answers
// the conformance `@T` states and `(as T).f` reads what an annotation of T
// binds f to. A member the expression rejects is dropped; one it cannot
// judge is kept, and the macro warns once — an unevaluable filter never
// silently hides model content.
type filterJudge struct {
	e       *env
	expr    string
	one     string // what it judges, one: "list item", "table row"
	many    string // what it judges, several: "list items", "table rows"
	kept    int    // elements the expression admitted
	dropped int    // elements the expression rejected
	unsure  int    // elements kept because the expression could not be judged
	why     error
}

// newFilterJudge is the macro call's filter expression, ready to judge the
// elements asked of it; one and many name them in the warning.
func (e *env) newFilterJudge(expr, one, many string) *filterJudge {
	return &filterJudge{e: e, expr: expr, one: one, many: many}
}

// admits is whether the element stays in the output; it never fails: an
// expression that cannot be judged keeps the element for the warning to
// report.
func (f *filterJudge) admits(id string) (bool, error) {
	keep, unsure, err := f.e.filterVerdict(id, f.expr)
	switch {
	case unsure:
		f.unsure++
		if f.why == nil {
			f.why = err
		}
	case keep:
		f.kept++
	default:
		f.dropped++
	}
	return keep, nil
}

// warning is what the macro warns when the expression could not judge
// every member it was asked of (MC-19, MC-7), nothing when it judged them
// all or none was judged at all. nil, for a macro without a filter, warns
// nothing.
func (f *filterJudge) warning() string {
	switch {
	case f == nil || f.unsure == 0:
		return ""
	case f.kept == 0 && f.dropped == 0:
		return fmt.Sprintf("the filter could not judge any %s: %v", f.one, f.why)
	default:
		return fmt.Sprintf("the filter could not judge %d of %d %s: %v",
			f.unsure, f.kept+f.dropped+f.unsure, f.many, f.why)
	}
}

// filterAsk is one element-filter verdict question: the element and the
// expression asked about it.
type filterAsk struct{ id, expr string }

// filterVerdict is what a filter expression answered for one element:
// admitted, or kept without a verdict, with the reason. A verdict does not
// depend on the page showing the element (MC-3), so it is memoized on the
// env, as a view's rendering is (MC-21).
type filterVerdict struct {
	keep   bool
	unsure bool
	err    error
}

// filterVerdict is the element's verdict for the expression, evaluated
// once per (element, expression) and remembered.
func (e *env) filterVerdict(id, expr string) (keep, unsure bool, err error) {
	if e.filterVerdicts == nil {
		e.filterVerdicts = map[filterAsk]filterVerdict{}
	}
	key := filterAsk{id, expr}
	if v, ok := e.filterVerdicts[key]; ok {
		return v.keep, v.unsure, v.err
	}
	v := e.evaluateFilter(id, expr)
	e.filterVerdicts[key] = v
	return v.keep, v.unsure, v.err
}

// evaluateFilter evaluates the expression with the element as its subject.
// A true or false answer decides; nothing is not true, so it selects
// nothing; any other answer, like an expression that does not evaluate, is
// no verdict: the element is kept, and the reason reported.
func (e *env) evaluateFilter(id, expr string) filterVerdict {
	qn, err := e.names.qualifiedName(id)
	if err != nil {
		return filterVerdict{keep: true, unsure: true, err: err}
	}
	v, err := e.m.Evaluate(e.ctx, qn, expr)
	if err != nil {
		return filterVerdict{keep: true, unsure: true, err: err}
	}
	if b, ok := v.(opensysml.Bool); ok {
		return filterVerdict{keep: bool(b)}
	}
	if filterNothing(v) {
		return filterVerdict{} // nothing is not true, so it selects nothing
	}
	return filterVerdict{keep: true, unsure: true,
		err: fmt.Errorf("the filter is not boolean-valued: it answers %v", v)}
}

// filterNothing is whether the value is no value at all.
func filterNothing(v opensysml.Value) bool {
	switch x := v.(type) {
	case nil, opensysml.Unset, opensysml.Null, opensysml.Undetermined:
		return true
	case opensysml.Sequence:
		return len(x) == 0
	}
	return false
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

// membersWritten is the written form of sysml-member-list: the macro as
// written, the rep attribute named-style like the other macros with more
// attributes than one, and the filter expression with it.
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
