// OpenSysML issues met while working on this tool: one entry each, with the
// version, what was seen, how to reproduce it, and the workaround used here.
// The short index lives in AGENTS.md §13; this file holds the detailed
// descriptions. Add an entry here and a one-line index entry there.

## 17. Docs of `assume constraint` and `require constraint` members are not exported

Found: 2026-12-03, against a build of the OpenSysML checkout at
`../sysmlv2/OpenSysML` (current as of that date). Not re-checked against the
commit `go.mod` pins (`6f9622b8a9`, 2026-11-10); if it is fixed upstream, the
fix will be noted here rather than the entry deleted.

### What was seen

A doc comment written in the body of a keyworded requirement constraint —
`assume constraint … { doc /* … */ }` or `require constraint … { doc /* … */
}` — cannot be read through the API surface this tool uses. All three reads
are empty:

- the all-elements `Query` (one value per element, `Select: ["owner"]`) lists
  no `Documentation` element owned by the constraint, so the doc is not an
  element of the export at all;
- `ElementProperties(constraint, "documentation")` returns no value, and so do
  `"ownedComment"` and `"ownedMember"`;
- the `Query` `documentation` property of the constraint is `""`.

### What it is not

The gap is specific to the `assume` / `require` members, not to constraints,
not to requirements, and not to features:

- a plain `constraint c4 { doc /* … */ }` owned by the same requirement exports
  its `Documentation` element (`P::r::c4::@0`) and reads through
  `ElementProperties` and `Model.Docs`;
- an `attribute att { doc /* … */ }` owned by the same requirement exports its
  doc too;
- a plain `constraint c3 { doc /* … */ }` owned by a part exports its doc;
- the requirement's own `doc` exports, as always.

The doc also is not attached anywhere else readable: the requirement's
`documentation` lists only its own docs, no second `Documentation` element
appears anywhere in the export, and `Query` returns no relationship elements
to follow.

The reflective layer supports the read — `deriveElementDocumentation`
(KerML 8.3.2.1.2) is implemented for any element
(`internal/semantic/semantics/documentation.go`, `annotations.go` case
`"documentation"`) and `documentationSymbols` finds `doc` members in the
constraint's scope — so the loss happens on the way to the export: the
element form the service serves (and the query evaluator's element index)
does not synthesize `Documentation` elements for the members of a
`RequirementConstraintMembership` (`AssumeMember` / `RequireMember` in the
AST; `internal/translate/export/rdf_out.go` lines around 2033 and 2049 write
those memberships).

### How to reproduce

```sysml
package P {
	requirement r {
		assume constraint c2 {
			doc /*other constraint text*/   // not exported
		}
		require constraint r1 {
			doc /*required constraint text*/ // not exported
		}
		constraint c4 {
			doc /*plain constraint doc*/     // exported, readable
		}
	}
}
```

Parse it with a sysml-grpc, then:

1. `Query` every element (`Select: ["owner"]`): `P::r::c4::@0`
   (`Documentation`) is there; no `Documentation` owned by `P::r::c2` or
   `P::r::r1` is.
2. `ElementProperties("P::r::c2", "documentation")`: empty.

### Impact

`sysml-requirement` (MC-26) shows an assumption constraint's name only; its
documentation cannot be shown. The unnamed assumption — the common
`assume constraint { doc /* … */ }` — shows nothing at all, since it has
neither a name nor a readable doc.

### Workaround

None. The macro reads `Model.Docs` per assumption (the read that answers for
every other element's docs), so the documentation appears without a change
here once the export includes it.

### Suggested fix

Wherever the element form creates `Documentation` elements for a member's
`doc` comments, treat the members of a `RequirementConstraintMembership` the
same; alternatively serve the reflective `documentation` feature of a
constraint usage from `documentationSymbols`, which already finds them.
