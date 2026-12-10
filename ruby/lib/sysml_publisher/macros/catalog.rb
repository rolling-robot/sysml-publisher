# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

module SysmlPublisher
  module Macros
    # Catalog is the block macro sysml-catalog::[<view>][], replaced by a
    # table of a view's exposed elements: one row per element of the
    # exposed tree that carries the view's filter metadata, with a Name
    # column and one column per metadata def attribute (MC-24). The target
    # names the view as sysml-name names an element (MC-15), the element
    # whose context the macro runs in without one; it must be a view typed
    # by the standard library's GridView, directly or through a view
    # definition specializing it. The exposed root and the filter come
    # solely from the view element and its expose / filter, so the user
    # never re-states them.
    Catalog = "sysml-catalog"

    # CatalogRole is the role of the block holding the catalog table, for
    # styling.
    CatalogRole = "sysml-catalog"

    # gridView_def is the standard-library view definition a catalog's
    # view is typed by. A view's type reference carries the library
    # qualified name, so the check needs no read of the library element
    # (AGENTS.md §13).
    GRID_VIEW_DEF = "StandardViewDefinitions::GridView"

    def self.register_catalog(reg)
      Registry.register_block(reg.ad_registry, reg.env, Catalog, [], nil,
                              lambda do |c|
                                v = CatalogTable.view_of_target(c.target, c.element, c.e)
                                ex = CatalogTable.exposure(c.model, v.id)
                                filter = CatalogTable.filter(c.model, v.id)
                                exposed = CatalogTable.exposed(c.e, ex)
                                rows = exposed.select do |el|
                                  !c.e.md.usages(el.id, filter.id).empty?
                                end
                                next nil if rows.empty? # nothing to show; the line is dropped (MC-12)

                                cols = CatalogTable.columns(c.e, filter.id)
                                CatalogTable.table_of(c.parent, c.page.id, c.e, filter.id, rows, cols)
                              end)
    end

    # CatalogColumn is one metadata def attribute shown as a catalog
    # column, with its presentation label and order.
    CatalogColumn = Data.define(:attr, :label, :order)

    module CatalogTable
      module_function

      # view_of_target is the view a sysml-catalog shows the catalog of
      # (MC-24): the view the target names, read as sysml-name reads an
      # element (MC-15), or the element whose context the macro runs in
      # without one (MC-2). The view must be a ViewUsage typed by the
      # library's GridView; a target naming no view, or a view typed by
      # anything else, fails the macro.
      def view_of_target(target, n, e)
        if target.empty?
          r = e.m.props(n.id, "name").element
          if r.metaclass != VIEW_METACLASS
            raise Error, "the element #{n.qualified_name} is a #{r.metaclass}, not a view; " \
                         "a catalog is a view's exposed elements"
          end
          return grid_view_typed(r, e)
        end

        is_view = ->(ref) { ref.metaclass == VIEW_METACLASS }
        v = e.names.resolve(target, n, is_view)
        grid_view_typed(v, e)
      rescue Names::UnknownNameError => first
        # No view of that name: say what the name is, if anything.
        begin
          other = e.names.resolve(target, n, nil)
        rescue StandardError
          raise first
        end
        raise Error, "#{e.names.qualified_name(other.id)} is a #{other.metaclass}, not a view"
      end

      # grid_view_typed is the view when it is typed by the library's
      # GridView, the error saying so when it is not.
      def grid_view_typed(v, e)
        unless typed_by_grid_view(e, v.id)
          raise Error, "the view #{v.qualified_name} is not typed by #{GRID_VIEW_DEF}; " \
                       "a catalog is a GridView's exposed elements"
        end
        v
      end

      # typed_by_grid_view is whether the view's types — those it gets
      # through typing, subsetting or redefinition (the API's derived type
      # answer) — reach the library's GridView: each type checked as
      # written, and, for a model element, the generals its owned
      # specializations name, breadth first, so a view typed by a
      # specializing view definition passes. The walk never reads a
      # library element (AGENTS.md §13): its references are checked as
      # they are, and a library element's own generals are unread.
      def typed_by_grid_view(e, view_id)
        seen = {}
        queue = e.m.types(view_id)
        until queue.empty?
          r = queue.shift
          return true if grid_view_ref?(r)

          next if !e.m.contains?(r.id) || seen[r.id]

          seen[r.id] = true
          p = e.m.props(r.id, "ownedSpecialization")
          p.refs("ownedSpecialization").each do |s|
            begin
              g = e.m.props(s.id, "general").ref("general")
            rescue Model::NoSuchElementError
              next # a library relationship that cannot be read (§13, 12)
            end
            queue << g unless g.id.empty?
          end
        end
        false
      end

      # grid_view_ref? is whether the reference is the library's GridView:
      # the reference carries the qualified name, so no library read is
      # made.
      def grid_view_ref?(r)
        r.metaclass == "ViewDefinition" && r.qualified_name == GRID_VIEW_DEF
      end

      # Exposure is one view's expose: root, the root the view exposes,
      # and recursive, whether it is a ** expose (the whole subtree) or a
      # * expose (the root's members only).
      Exposure = Data.define(:root, :recursive)

      # exposure reads a view element's exposes: one per NamespaceExpose
      # (direct) or MembershipExpose (recursive) relationship, in
      # declaration order, so a view with several expose statements
      # exposes all of their roots. An expose statement none of whose
      # roots can be read is skipped; a view with none that can is an
      # error.
      def exposure(m, view_id)
        p = m.props(view_id, "ownedRelationship")
        out = []
        p.refs("ownedRelationship").each do |r|
          case r.metaclass
          when "NamespaceExpose"
            ep = m.props(r.id, "memberNamespace", "importedNamespace")
            root = ep.ref("memberNamespace")
            root = ep.ref("importedNamespace") if root.id.empty?
            out << Exposure.new(root: root, recursive: false) unless root.id.empty?
          when "MembershipExpose"
            ep = m.props(r.id, "importedMembership")
            member = ep.ref("importedMembership")
            next if member.id.empty?

            mp = m.props(member.id, "memberElement")
            root = mp.ref("memberElement")
            out << Exposure.new(root: root, recursive: true) unless root.id.empty?
          end
        end
        raise Error, "this view exposes nothing" if out.empty?

        out
      end

      # filter reads a view element's filter: the metadata def its
      # ElementFilterMembership condition requires (the @<def> the
      # condition's input feature is typed by).
      def filter(m, view_id)
        p = m.props(view_id, "ownedRelationship")
        p.refs("ownedRelationship").each do |r|
          next unless r.metaclass == "ElementFilterMembership"

          cond = m.props(r.id, "condition").ref("condition")
          next if cond.id.empty?

          m.props(cond.id, "feature").refs("feature").each do |pin|
            m.props(pin.id, "type").refs("type").each do |ty|
              return ty if ty.metaclass == "MetadataDefinition"
            end
          end
        end
        raise Error, "this view has no element filter"
      end

      # exposed are the elements of the view's exposed trees, in order:
      # per expose statement, the direct members of its root for a *
      # expose, the whole subtree (BFS, member declaration order) for a **
      # expose, the root itself first in both — each element once, however
      # many exposes reach it.
      def exposed(e, exs)
        out = []
        seen = {}
        exs.each do |ex|
          if !ex.root.id.empty? && e.m.contains?(ex.root.id) && !seen[ex.root.id]
            out << ex.root
            seen[ex.root.id] = true
          end
          members = e.m.members(ex.root.id)
          if !ex.recursive
            members.each do |m|
              next if !e.m.contains?(m.id) || seen[m.id]

              seen[m.id] = true
              out << m
            end
            next
          end
          queue = members.dup
          until queue.empty?
            cur = queue.shift
            next if !e.m.contains?(cur.id) || seen[cur.id]

            seen[cur.id] = true
            out << cur
            queue.concat(e.m.members(cur.id))
          end
        end
        out
      end

      # columns are the columns of a catalog: the filter def's
      # attributes, each with its presentation label (the redefined
      # attribute's rep body, else its name) and order, ordered by order
      # ascending.
      def columns(e, filter_id)
        cols = e.md.attributes(filter_id).map do |a|
          label = e.md.label(a.id)
          label = e.names.name(a.id) if label.empty?
          CatalogColumn.new(attr: a, label: label, order: e.md.order(a.id))
        end
        # stable sort by order
        cols.each_with_index.sort_by { |(c, i)| [c.order, i] }.map(&:first)
      end

      # table_of is the catalog table: a Name column (each cell the
      # element's name, linked to its page), then one column per metadata
      # attribute, its header the presentation label, its cells the
      # element's value for the attribute — bound, else the def's
      # default/fixed, else "(no value)".
      def table_of(parent, from, e, filter_id, rows, cols)
        tbl = Asciidoctor::Table.new(parent, {})
        ncols = cols.length + 1
        table_cols = ncols.times.map { |i| Asciidoctor::Table::Column.new(tbl, i, {}) }
        tbl.columns.concat(table_cols)
        no_value = %(<span class="no-value">#{Macros.escape(Values::NoValue)}</span>)
        # value_of is the element's value for a metadata attribute: bound
        # on its filter usage, else the filter def's (default or fixed),
        # else "(no value)".
        value_of = lambda do |usage, attr|
          return no_value if usage.empty?

          expr = e.md.value(usage, attr)
          return no_value if expr.empty?

          text = e.md.value_text(expr)
          return no_value if text.empty?

          Macros.escape(text)
        end
        # Header: Name, then the attributes' labels.
        header = [Macros.passthrough("Name")]
        cols.each do |c|
          header << Macros.passthrough(Macros.escape(c.label))
        end
        tbl.rows.body << header.each_with_index.map { |text, j| Asciidoctor::Table::Cell.new(table_cols[j], text, {}) }
        # Body: one row per exposed element carrying the filter metadata.
        rows.each do |row|
          us = e.md.usages(row.id, filter_id)
          usage = us.empty? ? "" : us[0].id
          begin
            name = e.names.name(row.id)
          rescue StandardError
            name = row.qualified_name.split("::").last # a read hiccup: the raw name
          end
          link = begin
            e.link_to(parent, from, row.id, Macros.escape(name))
          rescue StandardError
            Macros.escape(name)
          end
          cells = [Macros.passthrough(link)]
          cols.each do |c|
            cells << Macros.passthrough(value_of.(usage, c.attr.id))
          end
          tbl.rows.body << cells.each_with_index.map { |text, j| Asciidoctor::Table::Cell.new(table_cols[j], text, {}) }
        end
        tbl.update_attributes("role" => CatalogRole)
        tbl.has_header_option = true
        tbl.send :partition_header_footer, {}
        tbl.attributes["colcount"] = tbl.columns.size
        tbl.assign_column_widths
        tbl
      end
    end
  end
end
