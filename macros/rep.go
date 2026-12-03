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
// one inserts it as plain text, not read as AsciiDoc (MC-16); the block one
// parses each body as AsciiDoc (MC-27).
const Rep = "sysml-rep"

// RepRole is the role of the open block the block macro's parsed content is
// put in, for styling.
const RepRole = "sysml-rep"

func registerRep(g *asciidoctor.ExtensionGroup, e *env) {
	inline(g, e, Rep, &asciidoctor.MacroOptions{Regexp: optionalTargetRx(Rep), PositionalAttributes: []string{"language"}},
		func(name, sep, target string, attrs map[string]any) string {
			return name + sep + target + "[" + repLanguage(attrs) + "]"
		},
		func(c call[asciidoctor.Node]) (string, error) {
			language := repLanguage(c.attrs)
			if language == "" {
				return "", fmt.Errorf("no language named; write %s:[<element>][<language>]", Rep)
			}
			id, name := c.page.id, c.page.qualifiedName
			if c.target != "" {
				var err error
				if id, err = nameTarget(c.target, c.page, e); err != nil {
					return "", err
				}
				if name, err = e.names.qualifiedName(id); err != nil {
					return "", err
				}
			}
			reps, err := e.m.Representations(e.ctx, id)
			if err != nil {
				return "", err
			}
			var bodies []string
			for _, r := range reps {
				if strings.EqualFold(r.Language, language) {
					bodies = append(bodies, strings.TrimSpace(r.Body))
				}
			}
			if len(bodies) == 0 {
				return "", fmt.Errorf("%s has no representation in language %q", name, language)
			}
			return html.EscapeString(strings.Join(bodies, "\n")), nil
		})
}

// repLanguage is the language attribute of a sysml-rep macro, unescaped
// (inline macros run after special characters are escaped) and trimmed.
func repLanguage(attrs map[string]any) string {
	language, _ := attrs["language"].(string)
	return strings.TrimSpace(html.UnescapeString(language))
}

// registerRepBlock registers the block macro sysml-rep::[<element>][<language>],
// which inserts the same representations the inline one shows (MC-27), each
// body parsed as AsciiDoc into an open block (the second reading of model
// text as AsciiDoc, with sysml-doc, MC-10); macros in the body still
// describe the page's element.
func registerRepBlock(g *asciidoctor.ExtensionGroup, e *env) {
	block(g, e, Rep, &asciidoctor.MacroOptions{PositionalAttributes: []string{"language"}},
		func(name, sep, target string, attrs map[string]any) string {
			return name + sep + target + "[" + repLanguage(attrs) + "]"
		},
		func(c call[asciidoctor.StructuralNode]) (asciidoctor.StructuralNode, error) {
			language := repLanguage(c.attrs)
			if language == "" {
				return nil, fmt.Errorf("no language named; write %s::[<element>][<language>]", Rep)
			}
			id, name := c.page.id, c.page.qualifiedName
			if c.target != "" {
				var err error
				if id, err = nameTarget(c.target, c.page, e); err != nil {
					return nil, err
				}
				if name, err = e.names.qualifiedName(id); err != nil {
					return nil, err
				}
			}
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
			if len(bodies) == 0 {
				return nil, fmt.Errorf("%s has no representation in language %q", name, language)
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
