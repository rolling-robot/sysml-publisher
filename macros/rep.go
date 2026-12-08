// Copyright 2026 Petr Mukhachev
// SPDX-License-Identifier: MIT

package macros

import (
	"fmt"
	"html"
	"strings"

	asciidoctor "github.com/rolling-robot/asciidoctorg"
)

// Rep is the macro name of the inline macro sysml-rep:[<element>][<language>]
// and the block macro sysml-rep::[<element>][<language>]: the body of the
// textual representation in that language that the element owns, or, when it
// owns none, the nearest one it inherits. The inline one inserts the body
// read as inline AsciiDoc, its markup processed (MC-16); the block one
// parses each body as AsciiDoc blocks (MC-27).
const Rep = "sysml-rep"

// RepRole is the role of the open block the block macro's parsed content is
// put in, for styling.
const RepRole = "sysml-rep"

// repHints are the no-language error's syntax hints of the two forms.
const (
	repInlineHint = "sysml-rep:[<element>][<language>]"
	repBlockHint  = "sysml-rep::[<element>][<language>]"
)

// repNode is the joined bodies of one element's representations in a
// language, wrapped in an unquoted quoted-phrase node carrying
// subs=normal: Asciidoctor applies the inline substitutions to the text —
// bold, monospace, links, the sysml-* inline macros — and writes the
// result where the macro sat (MC-16). The body is model text read as
// AsciiDoc, the inline reading alongside the block one of MC-27. The
// phrase node carries the element's id as the sysml-element attribute, so
// the macros in the body describe that element, not the page's.
func repNode(c call[asciidoctor.Node], bodies []string, id string) (*asciidoctor.PhraseNode, error) {
	n, err := asciidoctor.CreatePhraseNode(c.parent, "quoted", strings.Join(bodies, "\n"),
		asciidoctor.Attributes{"subs": "normal"}, nil)
	if err != nil {
		return nil, err
	}
	n.SetAttr(AttrElement, id, true)
	return n, nil
}

func registerRep(g *asciidoctor.ExtensionGroup, e *env) {
	inlineNode(g, e, Rep, &asciidoctor.MacroOptions{Regexp: optionalTargetRx(Rep), PositionalAttributes: []string{"language"}},
		func(name, sep, target string, attrs map[string]any) string {
			return name + sep + target + "[" + repLanguage(attrs) + "]"
		},
		func(c call[asciidoctor.Node]) (*asciidoctor.PhraseNode, error) {
			bodies, id, _, err := repBodies(c, e, repInlineHint)
			if err != nil {
				return nil, err
			}
			return repNode(c, bodies, id)
		})
}

// repBodies reads the language attribute and the bodies of the target's
// representations in it, own ones first, else the nearest inherited
// (MC-16's and MC-27's read). hint is the form's syntax in the no-language
// error. The second answer is the element's id, whose body the macros in it
// describe; the third is its name as read, for failure messages.
func repBodies[P asciidoctor.Node](c call[P], e *env, hint string) ([]string, string, string, error) {
	language := repLanguage(c.attrs)
	if language == "" {
		return nil, "", "", fmt.Errorf("no language named; write %s", hint)
	}
	id, name := c.element.id, c.element.qualifiedName
	if c.target != "" {
		var err error
		if id, err = nameTarget(c.target, c.element, e); err != nil {
			return nil, "", "", err
		}
		if name, err = e.names.qualifiedName(id); err != nil {
			return nil, "", "", err
		}
	}
	bodies, err := elementReps(e, id, language)
	if err != nil {
		return nil, "", "", err
	}
	if len(bodies) == 0 {
		return nil, "", "", fmt.Errorf("%s has no representation in language %q, own or inherited", name, language)
	}
	return bodies, id, name, nil
}

// elementReps are the bodies of the element's representations in the
// language: its own, in declaration order; none, the nearest inherited
// ones — its specializations breadth first, nearest first, each once, the
// first reached element with one in the language giving its bodies (PG-7's
// walk, as the list macros' rep attribute reads them, MC-33). OpenSysML
// rejects specialization cycles; the visited set keeps the walk safe
// regardless.
func elementReps(e *env, id, language string) ([]string, error) {
	bodies, err := ownReps(e, id, language)
	if err != nil || len(bodies) > 0 {
		return bodies, err
	}
	seen := map[string]bool{id: true}
	frontier := []string{id}
	for len(frontier) > 0 {
		var next []string
		for _, id := range frontier {
			generals, err := e.m.Generals(e.ctx, id)
			if err != nil {
				return nil, err
			}
			for _, gen := range generals {
				if seen[gen] {
					continue
				}
				seen[gen] = true
				bodies, err := ownReps(e, gen, language)
				if err != nil {
					return nil, err
				}
				if len(bodies) > 0 {
					return bodies, nil
				}
				next = append(next, gen)
			}
		}
		frontier = next
	}
	return nil, nil
}

// ownReps are the bodies of the element's own representations in the
// language, in declaration order, each trimmed.
func ownReps(e *env, id, language string) ([]string, error) {
	reps, err := e.m.Representations(e.ctx, id)
	if err != nil {
		return nil, err
	}
	var bodies []string
	for _, r := range reps {
		if strings.EqualFold(r.Language, language) {
			bodies = append(bodies, strings.TrimSpace(r.Body))
		}
	}
	return bodies, nil
}

// repLanguage is the language attribute of a sysml-rep macro, unescaped
// (inline macros run after special characters are escaped) and trimmed.
func repLanguage(attrs map[string]any) string {
	return attrLanguage(attrs, "language")
}

// repAttr is the rep attribute of a list macro (MC-33), unescaped and
// trimmed; "" when the macro has none.
func repAttr(attrs map[string]any) string {
	return attrLanguage(attrs, "rep")
}

// attrLanguage is an attribute naming a representation language, unescaped
// and trimmed.
func attrLanguage(attrs map[string]any, key string) string {
	language, _ := attrs[key].(string)
	return strings.TrimSpace(html.UnescapeString(language))
}

// repWritten is the written form of a list macro whose only attribute is
// rep: the macro as written, the language when given, [] otherwise.
func repWritten(name, sep, target string, attrs map[string]any) string {
	attrsText := "[]"
	if language := repAttr(attrs); language != "" {
		attrsText = "[" + language + "]"
	}
	return name + sep + target + attrsText
}

// repItems is the rep attribute of a list macro (MC-33): the language whose
// representation each list item is built from. The body is read as AsciiDoc
// blocks, like sysml-rep:: inserts a body (MC-27): its first non-blank line
// as a header gives the item's text (addItem), a body without one the
// {empty} text, and the rest the item's attached blocks. An item whose
// element has no representation in the language, own or inherited, falls
// back to the item's default text, and the macro warns once.
type repItems struct {
	language string // "" when the macro has no rep attribute
	found    int    // items whose text came from a representation
	missing  int    // items that fell back to their default text
}

// repOf is the macro call's rep attribute.
func repOf(attrs map[string]any) *repItems {
	return &repItems{language: repAttr(attrs)}
}

// enabled is whether the macro has a rep attribute naming a language.
func (r *repItems) enabled() bool { return r.language != "" }

// text is the list item's text from the element's representations in the
// language: the bodies joined, raw, for addItem to split at a header and
// parse as the item's blocks — the reading sysml-rep:: gives a body
// (MC-27). The answer is "" when the element has none: the caller falls
// back to the item's default text and says so with missed.
func (r *repItems) text(e *env, id string) (string, error) {
	bodies, err := r.bodies(e, id)
	if err != nil {
		return "", err
	}
	if len(bodies) == 0 {
		return "", nil
	}
	r.found++
	return strings.Join(bodies, "\n"), nil
}

// missed says the item fell back to its default text, for the warning.
func (r *repItems) missed() { r.missing++ }

// warning is what the macro warns when items fell back (MC-19, MC-7),
// nothing when every item asked came from a representation or none did.
func (r *repItems) warning() string {
	switch {
	case r.missing == 0:
		return ""
	case r.found == 0:
		return fmt.Sprintf("no list item has a representation in language %q", r.language)
	default:
		return fmt.Sprintf("%d of %d list items have no representation in language %q",
			r.missing, r.found+r.missing, r.language)
	}
}

// bodies are the element's representations in the language, own ones first;
// none, the nearest inherited ones (elementReps, PG-7's walk; Generals stops
// at library elements without reading them, AGENTS §13, 13).
func (r *repItems) bodies(e *env, id string) ([]string, error) {
	return elementReps(e, id, r.language)
}

// repEmptyText is the principal text of a list item whose representation
// body has no AsciiDoc header (MC-33): the built-in {empty} attribute
// resolves to nothing, so the item carries the attached blocks and no line
// of its own.
const repEmptyText = "{empty}"

// addItem is a list item of a list macro: the text, and, when it came from
// the element's representation (MC-33), the element's id as the
// sysml-element attribute, so the macros in the body describe the element
// the item is of — the usage, when the representation is inherited — not
// the page's. A fallback item, the default text, carries none. The body's
// first non-blank line as an AsciiDoc header (repHeader) gives the item the
// header's title as its text and parses the content after it as the item's
// attached blocks; a body without a header gives the item the {empty} text
// and parses the whole body as its attached blocks, the macros in them
// describing the item's element like a title's.
func addItem(list *asciidoctor.List, id, text string, fromRep bool) (*asciidoctor.ListItem, error) {
	var rest string
	if fromRep {
		body := text
		title, content, ok := repHeader(body)
		if ok {
			text, rest = title, content
		} else {
			text, rest = repEmptyText, body
		}
	}
	item, err := asciidoctor.CreateListItem(list, text)
	if err != nil {
		return nil, err
	}
	if fromRep {
		item.SetAttr(AttrElement, id, true)
		if rest != "" {
			if err := asciidoctor.ParseContent(item, rest, nil); err != nil {
				return nil, fmt.Errorf("parsing the representation body after the header: %w", err)
			}
		}
	}
	return item, nil
}

// repHeader splits a representation body at its AsciiDoc header (MC-33):
// a body whose first non-blank line is the doctitle form — one =, then
// whitespace and text, Asciidoctor's level-0 atx title, the same line the
// page rendering reads for the page title (PG-10; Asciidoctor skips the
// blank lines before it) — gives the title and the content after that
// line, ok true: a list item whose line is the title and whose attached
// blocks are the content. A body without one gives ok false and no answer.
func repHeader(body string) (title, rest string, ok bool) {
	lines := strings.Split(body, "\n")
	i := 0
	for i < len(lines) && strings.TrimSpace(lines[i]) == "" {
		i++
	}
	if i == len(lines) {
		return "", "", false
	}
	line := lines[i]
	// The doctitle form is a single = followed by whitespace and text
	// (Asciidoctor's AtxSectionTitleRx at level 0): =T and ==T are not it.
	if len(line) < 2 || line[0] != '=' || (line[1] != ' ' && line[1] != '\t') {
		return "", "", false
	}
	title = strings.TrimSpace(line[1:])
	if title == "" {
		return "", "", false
	}
	// A trailing marker of the opening's length closes the title, as the
	// atx rule has it: "= T =" titles T, "= T= " does not.
	if s := strings.TrimRight(title, " \t"); len(s) > 1 && strings.HasSuffix(s, "=") {
		if before := strings.TrimRight(s[:len(s)-1], " \t"); before != "" && len(s)-len(before) > 1 {
			title = before
		}
	}
	return title, strings.Join(lines[i+1:], "\n"), true
}

// registerRepBlock registers the block macro sysml-rep::[<element>][<language>],
// which parses each body the inline one inserts as blocks into an open
// block (the block reading of model text as AsciiDoc, with sysml-doc,
// MC-10). The open block carries the element's id as the sysml-element
// attribute: the macros in the bodies describe the element the
// representations belong to, not the page's.
func registerRepBlock(g *asciidoctor.ExtensionGroup, e *env) {
	block(g, e, Rep, &asciidoctor.MacroOptions{PositionalAttributes: []string{"language"}},
		func(name, sep, target string, attrs map[string]any) string {
			return name + sep + target + "[" + repLanguage(attrs) + "]"
		},
		func(c call[asciidoctor.StructuralNode]) (asciidoctor.StructuralNode, error) {
			bodies, id, name, err := repBodies(c, e, repBlockHint)
			if err != nil {
				return nil, err
			}
			block, err := asciidoctor.CreateOpenBlock(c.parent, nil, asciidoctor.Attributes{"role": RepRole}, nil)
			if err != nil {
				return nil, err
			}
			block.SetAttr(AttrElement, id, true)
			for _, body := range bodies {
				if err := asciidoctor.ParseContent(block, body, nil); err != nil {
					return nil, fmt.Errorf("parsing the representation of %s: %w", name, err)
				}
			}
			return block, nil
		})
}
