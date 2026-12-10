# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

require "base64"

module SysmlPublisher
  module Macros
    # View is the block macro sysml-view::[<view>][], replaced by a view of
    # the model as OpenSysML renders it (MC-21): a diagram as a picture, a
    # table view as a table. Its renderer attribute names the renderer the
    # view is written by: dot (the default, laid out as SVG), mermaid
    # (drawn in the browser), or plantuml, d2 and drawio (their source).
    # Without a target it shows the page's element, which must then be a
    # view; a target names the view as sysml-name does (MC-15). Views are
    # rendered by the host's Views (Registry#set_views).
    View = "sysml-view"

    # The renderers sysml-view's renderer attribute names (MC-21).
    # RendererDOT is the default and the only one that needs a program
    # (Graphviz's dot); the others are the renderer's source, written by
    # the host's Views.
    RendererDOT = "dot"
    RendererMermaid = "mermaid"
    RendererPlantUML = "plantuml"
    RendererD2 = "d2"
    RendererDrawio = "drawio"

    # ViewRole is the role of the block a view is put in, for styling.
    ViewRole = "sysml-view"

    # AttrView is the attribute of the block a view is put in (MC-21): the
    # view's qualified name. As links are anchor nodes (AttrLink), a view
    # is an ordinary node the document's converter writes: a diagram an
    # image block, whose target is the SVG as a data: URI, a table view a
    # table, a view a renderer writes as source a listing or, for mermaid,
    # a pre the site draws. html5 writes the diagram as <img src="data:...">;
    # a converter for another output can tell the block by AttrView and
    # write the picture its own way (Confluence's <ac:image> with an
    # attachment), taking the SVG from ViewNode.view_svg and a renderer's
    # source from ViewNode.view_source.
    AttrView = "sysml-view"

    # AttrViewRenderer is the attribute of the block a view a renderer
    # writes as source is put in: the renderer's name (mermaid, plantuml,
    # d2, drawio). It is absent from an SVG picture and a table.
    AttrViewRenderer = "sysml-view-renderer"

    # AttrViewSource is the attribute of the block a view a renderer
    # writes as source is put in: the renderer's source text, for an
    # output that renders it itself.
    AttrViewSource = "sysml-view-source"

    # Rendering is a rendered view: a diagram, a table, or a renderer's
    # source. svg is a diagram, as a standalone SVG document; nil for a
    # table or a source rendering. table is a table view's cells, row by
    # row, the header row first. source is a view written as text by a
    # renderer other than dot (mermaid, plantuml, d2, drawio), for the
    # page or the output to render or show; empty for a diagram and a
    # table, and renderer is the renderer source is written in; empty for
    # a diagram and a table.
    Rendering = Data.define(:svg, :table, :source, :renderer)

    # view_metaclass is the metaclass of the elements sysml-view shows.
    VIEW_METACLASS = "ViewUsage"

    # renderers are the names sysml-view's renderer attribute takes, the
    # default first.
    def self.renderers
      [RendererDOT, RendererMermaid, RendererPlantUML, RendererD2, RendererDrawio]
    end

    def self.register_view(reg)
      Registry.register_block(reg.ad_registry, reg.env, View, [],
                              ->(name, sep, target, attrs) { ViewNode.view_written(name, sep, target, attrs) },
                              lambda do |c|
                                v = ViewNode.view_target(c.target, c.element, c.e)
                                raise Error, "views are not rendered here (no view renderer)" if c.e.views.nil?

                                renderer = ViewNode.renderer(c.attrs)
                                qn = c.e.names.qualified_name(v.id)
                                r = c.e.render_view(qn, renderer)
                                got = r.renderer.to_s.empty? ? renderer : r.renderer
                                b =
                                  if r.svg
                                    ViewNode.diagram(c.parent, r.svg, c.e.names.name(v.id))
                                  elsif r.table
                                    ViewNode.table(c.parent, r.table)
                                  elsif !r.source.to_s.empty?
                                    ViewNode.source_block(c.parent, r.source, got)
                                  else
                                    raise Error, "the #{got} renderer gave no rendering of #{qn}"
                                  end
                                # The parser keeps a block macro's block as
                                # made, without the macro's attributes or the
                                # title written above it (.Title).
                                b.update_attributes("role" => ViewRole, AttrView => qn)
                                b.title = c.attrs["title"] if c.attrs["title"].is_a?(String)
                                b
                              end)
    end

    module ViewNode
      module_function

      # view_target is the view a sysml-view target names (MC-15), or the
      # element whose context the macro runs in without a target; an
      # element that is no view fails the macro.
      def view_target(target, n, e)
        if target.empty?
          r = e.m.props(n.id, "name").element
          if r.metaclass != VIEW_METACLASS
            raise Error, "the element #{n.qualified_name} is a #{r.metaclass}, not a view; name a view"
          end
          return r
        end

        is_view = ->(ref) { ref.metaclass == VIEW_METACLASS }
        e.names.resolve(target, n, is_view)
      rescue Names::UnknownNameError => first
        # No view of that name: say what the name is, if anything.
        begin
          other = e.names.resolve(target, n, nil)
        rescue StandardError
          raise first
        end
        raise Error, "#{e.names.qualified_name(other.id)} is a #{other.metaclass}, not a view"
      end

      # render_view renders the view with the named renderer: the default
      # through Views, another through RendererViews. A host that names no
      # renderers fails the macro rather than quietly writing the default
      # one.
      def render_view(env, qualified_name, renderer)
        if renderer == RendererDOT
          return env.views.render(qualified_name)
        end

        unless env.views.respond_to?(:render_with)
          raise Error, "renderer #{renderer.inspect} is not available here; the view renderer names no renderers"
        end
        env.views.render_with(qualified_name, renderer)
      end

      # renderer is the renderer a sysml-view names with its renderer
      # attribute, dot without one; case-insensitive and trimmed. An
      # unknown renderer is the macro's failure, naming the ones it takes.
      def renderer(attrs)
        name = attrs["renderer"].to_s
        name = CGI.unescapeHTML(name).strip.downcase
        return RendererDOT if name.empty?

        return name if Macros.renderers.include?(name)

        raise Error, "renderer #{name.inspect} is not one this macro renders with; " \
                     "write renderer=#{Macros.renderers.join(', ')}"
      end

      # view_written is the macro as written, with its renderer when it
      # names one.
      def view_written(name, sep, target, attrs)
        renderer = attrs["renderer"].to_s
        renderer = CGI.unescapeHTML(renderer).strip
        return "#{name}#{sep}#{target}[]" if renderer.empty?

        "#{name}#{sep}#{target}[renderer=#{renderer}]"
      end

      # svg_data_uri is how a diagram's SVG is put in its image block's
      # target.
      SVG_DATA_URI = "data:image/svg+xml;base64,"

      # diagram is a diagram as an image block: its target the SVG as a
      # data: URI, so the picture needs no file, its alternative text the
      # view's name.
      def diagram(parent, svg, name)
        Asciidoctor::Block.new(parent, :image,
                               attributes: { "target" => SVG_DATA_URI + Base64.strict_encode64(svg),
                                             "alt" => name })
      end

      # source_block is a view a renderer writes as source: a pre of class
      # mermaid, which the site's mermaid.js draws, for mermaid; a listing
      # of the source for plantuml, d2 and drawio. The block carries the
      # renderer and its source (AttrViewRenderer, AttrViewSource), for an
      # output that renders it itself. Mermaid is put in an open block,
      # since a pass block shows no title (MC-21).
      def source_block(parent, source, renderer)
        b = if renderer == RendererMermaid
              open = Asciidoctor::Block.new(parent, :open, {})
              open << Asciidoctor::Block.new(open, :pass, content_model: :raw,
                                                          source: %(<pre class="mermaid">#{Macros.escape(source)}</pre>))
              open
            else
              Asciidoctor::Block.new(parent, :listing, source: source,
                                                       content_model: :verbatim,
                                                       attributes: { "style" => "source",
                                                                     "language" => renderer })
            end
        b.set_attr(AttrViewRenderer, renderer, true)
        b.set_attr(AttrViewSource, source, true)
        b
      end

      # view_svg is the SVG of a diagram sysml-view put in, for a
      # converter that writes it elsewhere than in the page (an
      # attachment): node is the image block, carrying AttrView. nil for
      # any other node.
      def view_svg(node)
        return nil unless node.attr(AttrView, nil, false).is_a?(String)

        target = node.attr("target", nil, false).to_s
        return nil unless target.start_with?(SVG_DATA_URI)

        Base64.decode64(target.delete_prefix(SVG_DATA_URI))
      end

      # view_source is the source of a view sysml-view put in with a
      # renderer other than dot (mermaid, plantuml, d2, drawio), and the
      # renderer that wrote it, for an output that renders it itself:
      # node is the block, carrying AttrView. nil for an SVG picture, a
      # table or any other node.
      def view_source(node)
        return nil unless node.attr(AttrView, nil, false).is_a?(String)

        source = node.attr(AttrViewSource, nil, false).to_s
        return nil if source.empty?

        [source, node.attr(AttrViewRenderer, nil, false).to_s]
      end

      # table is a table view as an AsciiDoc table: the first row is the
      # header. Cells are model text, escaped and passed through.
      def table(parent, rows)
        raise Error, "the table view has no columns" if rows.empty?

        tbl = Asciidoctor::Table.new(parent, {})
        cols = rows[0].length.times.map { |i| Asciidoctor::Table::Column.new(tbl, i, {}) }
        tbl.columns.concat(cols)
        rows.each do |cells_text|
          cells = cells_text.each_with_index.map do |text, j|
            Asciidoctor::Table::Cell.new(cols[j], passthrough_cell(text), {})
          end
          # The header is a body row until the partition moves it to the
          # head, exactly as the parser's rows are.
          tbl.rows.body << cells
        end
        tbl.has_header_option = true
        tbl.send :partition_header_footer, {}
        tbl.attributes["colcount"] = tbl.columns.size
        tbl.assign_column_widths
        tbl
      end

      # passthrough_cell is a table cell's text, escaped and passed
      # through, as the other tables' cells are.
      def passthrough_cell(text)
        Macros.passthrough(Macros.escape(text))
      end
    end
  end
end
