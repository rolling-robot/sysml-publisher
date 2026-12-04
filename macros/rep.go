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
// textual representation in that language that the element owns. The inline
// one inserts the body read as inline AsciiDoc, its markup processed
// (MC-16); the block one parses each body as AsciiDoc blocks (MC-27).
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
// AsciiDoc, the inline reading alongside the block one of MC-27.
func repNode(c call[asciidoctor.Node], bodies []string) (*asciidoctor.PhraseNode, error) {
	return asciidoctor.CreatePhraseNode(c.parent, "quoted", strings.Join(bodies, "\n"),
		asciidoctor.Attributes{"subs": "normal"}, nil)
}

func registerRep(g *asciidoctor.ExtensionGroup, e *env) {
	inlineNode(g, e, Rep, &asciidoctor.MacroOptions{Regexp: optionalTargetRx(Rep), PositionalAttributes: []string{"language"}},
		func(name, sep, target string, attrs map[string]any) string {
			return name + sep + target + "[" + repLanguage(attrs) + "]"
		},
		func(c call[asciidoctor.Node]) (*asciidoctor.PhraseNode, error) {
			bodies, _, err := repBodies(c, e, repInlineHint)
			if err != nil {
				return nil, err
			}
			return repNode(c, bodies)
		})
}

// repBodies reads the language attribute and the bodies of the target's own
// representations in it, joined in declaration order (MC-16's read, MC-27
// and MC-16 alike). hint is the form's syntax in the no-language error. The
// second answer is the element's name as read, for failure messages.
func repBodies[P asciidoctor.Node](c call[P], e *env, hint string) ([]string, string, error) {
	language := repLanguage(c.attrs)
	if language == "" {
		return nil, "", fmt.Errorf("no language named; write %s", hint)
	}
	id, name := c.page.id, c.page.qualifiedName
	if c.target != "" {
		var err error
		if id, err = nameTarget(c.target, c.page, e); err != nil {
			return nil, "", err
		}
		if name, err = e.names.qualifiedName(id); err != nil {
			return nil, "", err
		}
	}
	reps, err := e.m.Representations(e.ctx, id)
	if err != nil {
		return nil, "", err
	}
	var bodies []string
	for _, r := range reps {
		if strings.EqualFold(r.Language, language) {
			bodies = append(bodies, strings.TrimSpace(r.Body))
		}
	}
	if len(bodies) == 0 {
		return nil, "", fmt.Errorf("%s has no representation in language %q", name, language)
	}
	return bodies, name, nil
}

// repLanguage is the language attribute of a sysml-rep macro, unescaped
// (inline macros run after special characters are escaped) and trimmed.
func repLanguage(attrs map[string]any) string {
	language, _ := attrs["language"].(string)
	return strings.TrimSpace(html.UnescapeString(language))
}

// registerRepBlock registers the block macro sysml-rep::[<element>][<language>],
// which parses each body the inline one inserts as blocks into an open
// block (the block reading of model text as AsciiDoc, with sysml-doc,
// MC-10); macros in the body still describe the page's element.
func registerRepBlock(g *asciidoctor.ExtensionGroup, e *env) {
	block(g, e, Rep, &asciidoctor.MacroOptions{PositionalAttributes: []string{"language"}},
		func(name, sep, target string, attrs map[string]any) string {
			return name + sep + target + "[" + repLanguage(attrs) + "]"
		},
		func(c call[asciidoctor.StructuralNode]) (asciidoctor.StructuralNode, error) {
			bodies, name, err := repBodies(c, e, repBlockHint)
			if err != nil {
				return nil, err
			}
			block, err := asciidoctor.CreateOpenBlock(c.parent, nil, asciidoctor.Attributes{"role": RepRole}, nil)
			if err != nil {
				return nil, err
			}
			for _, body := range bodies {
				if err := asciidoctor.ParseContent(block, body, nil); err != nil {
					return nil, fmt.Errorf("parsing the representation of %s: %w", name, err)
				}
			}
			return block, nil
		})
}
