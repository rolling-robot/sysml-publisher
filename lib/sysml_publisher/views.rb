# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# The views module renders SysML v2 views, for the sysml-view macro
# (requirement MC-21): the Service writes a view with
# Model#render_view in the renderer the macro names. dot, the default,
# is laid out as SVG by Graphviz's dot; mermaid is the source the page's
# mermaid.js draws; plantuml, d2 and drawio are their source text, which the
# page shows as a listing. Only dot needs a program, and a table view is
# shown as a table only by it: the table and matrix forms (markdown, csv,
# tsv) are not renderers sysml-view offers.
#
#	reg.set_views(SysmlPublisher::Views::InProcess.new(model: m))
module SysmlPublisher
  module Views
    # Rendering is a rendered view: a diagram, a table, or a renderer's
    # source.
    #
    # svg is a diagram, as a standalone SVG document; nil for a table or a
    # source rendering. table is a table view's cells, row by row, the
    # header row first. source is a view written as text by a renderer
    # other than dot (mermaid, plantuml, d2, drawio), for the page or the
    # output to render or show; empty for a diagram and a table, and
    # renderer is the renderer source is written in; empty for a diagram
    # and a table.
    # Rendering is a rendered view: a diagram, a table, or a renderer's
    # source — Macros::Rendering (view.rb).
    Rendering = Macros::Rendering

    # Result is one view's rendering, kept in the cache: the failure too,
    # so a view the service refuses is refused once.
    Result = Data.define(:rendering, :error)

    # The form each renderer writes the view in. Only these are renderers
    # sysml-view offers (Macros.renderers); the table and matrix forms
    # (markdown, csv, tsv) are not.
    RENDERER_FORMS = {
      Macros::RendererDOT => "dot",
      Macros::RendererMermaid => "mermaid",
      Macros::RendererPlantUML => "plantuml",
      Macros::RendererD2 => "d2",
      Macros::RendererDrawio => "drawio"
    }.freeze

    # InProcess renders views with the Service's RenderView, once per view
    # and renderer: it is a macros.Views (render) and a macros.RendererViews
    # (render_with). Renderings are kept, failures included, so a view
    # shown on several pages is rendered once. Safe for concurrent use.
    class InProcess
      # model is the open model whose views these are; the Service holds
      # the model and writes the views while the client is open. dot is
      # Graphviz's dot command, which lays a dot rendering out; "" runs
      # "dot" from PATH. Only the dot renderer needs it: the others are
      # their source, and a table is written from the rows the rendering
      # gives.
      attr_writer :dot

      def initialize(model:, dot: "")
        @model = model
        @dot = dot
        @mu = Mutex.new
        @cache = {}
      end

      # render renders the view with that qualified name with the default
      # renderer, dot: a diagram as SVG (the rendering's DOT form, then dot
      # -Tsvg), else a table, from the rows the rendering gives.
      def render(qualified_name)
        render_with(qualified_name, Macros::RendererDOT)
      end

      # render_with renders the view with that qualified name with the
      # named renderer (Macros.renderers): dot as render does, mermaid,
      # plantuml, d2 and drawio as their source, for the page to draw or
      # show. A view the renderer is not written in fails with the
      # renderer's message; no other form is written in its place.
      def render_with(qualified_name, renderer)
        renderer = renderer.to_s.strip.downcase
        renderer = Macros::RendererDOT if renderer.empty?
        form = RENDERER_FORMS[renderer]
        raise Error, "unknown renderer #{renderer.inspect}; the renderers are #{Macros.renderers.join(', ')}" unless form

        ask = [qualified_name, renderer]
        @mu.synchronize do
          return @cache[ask].rendering if @cache.key?(ask) && @cache[ask].error.nil?
          raise @cache[ask].error if @cache.key?(ask)

          @cache[ask] = render_now(qualified_name, renderer, form)
          r = @cache[ask]
          r.error.nil? ? r.rendering : raise(r.error)
        end
      end

      private

      # render_now asks the service for the view in the renderer's form:
      # dot is laid out as SVG, the others answer their source. The dot
      # renderer also shows a table view, from its data form: a table is
      # refused a diagram form, and only the data says that the view is
      # one. The other renderers write graph views only, so a table or
      # matrix view fails with the renderer's message.
      def render_now(qn, renderer, form)
        raise Error, "no model to render views from" unless @model

        begin
          rv = @model.render_view(qn, form: form)
        rescue Client::GRPCError => e
          rv = nil
          err = e
        end
        if rv && !rv.text.empty?
          if renderer == Macros::RendererDOT
            return diagram(rv.text)
          end

          return source(rv.text, renderer)
        end
        err = Error.new("the #{renderer} rendering is empty") if err.nil?
        return Result.new(rendering: nil, error: view_message(err, qn)) if renderer != Macros::RendererDOT

        # dot: a table view is refused the diagram form, and only the data
        # form says that the view is one.
        begin
          data = @model.render_view(qn)
        rescue Client::GRPCError
          return Result.new(rendering: nil, error: view_message(err, qn))
        end
        return Result.new(rendering: nil, error: view_message(err, qn)) if data.columns.empty?

        rows = [data.columns.dup]
        data.rows.each { |row| rows << row.dup }
        Result.new(rendering: Rendering.new(svg: nil, table: rows, source: "", renderer: ""), error: nil)
      end

      def diagram(dot_text)
        Result.new(rendering: Rendering.new(svg: layout(dot_text), table: nil, source: "", renderer: ""),
                   error: nil)
      end

      def source(text, renderer)
        Result.new(rendering: Rendering.new(svg: nil, table: nil, source: text, renderer: renderer),
                   error: nil)
      end

      # layout lays DOT out as SVG with dot -Tsvg.
      def layout(dot_text)
        program = @dot.empty? ? "dot" : @dot
        run(program, "dot", ["-Tsvg"], dot_text)
      end

      # view_message is a rendering the service refused, in the macro's
      # words: the service's own message, naming the view when the
      # service's does not.
      def view_message(err, qualified_name)
        return err unless err.is_a?(Client::GRPCError)

        msg = err.status.details || err.status.message
        msg = "#{qualified_name}: #{msg}" unless msg.start_with?(qualified_name)
        Error.new(msg) # the macro reports the message alone: no cause to keep
      end

      # run runs the program with stdin and returns its stdout. A program
      # that cannot be started is an error naming it; one that fails is an
      # error of the last line it wrote to stderr.
      def run(program, label, argv, stdin)
        require "open3"
        out, err, status = Open3.capture3(program, *argv, stdin_data: stdin)
        return out if status.success?

        raise Error, "#{label}: #{last_line(err, label, status)}"
      rescue Errno::ENOENT, Errno::EACCES => e
        raise Error, "cannot run #{label}: #{e.message}"
      end

      # last_line is the last line a failing program wrote to stderr,
      # without its "program: " prefix, or its exit status when it wrote
      # nothing.
      def last_line(stderr, program, status)
        lines = stderr.strip.split("\n")
        last = lines.last.to_s.strip
        return status.to_s if last.empty?

        last.delete_prefix("#{program}: ")
      end
    end
  end
end
