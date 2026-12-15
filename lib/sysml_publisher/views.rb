# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# The views module renders SysML v2 views, for the sysml-view macro
# (requirement MC-21): the Service writes a view with
# Model#render_view in the renderer the macro names. dot, the default,
# is laid out as SVG by Graphviz's dot; drawio is exported as SVG by
# draw.io's own export command; mermaid is the source the page's
# mermaid.js draws; plantuml and d2 are their source text, which the
# page shows as a listing. Only dot needs a program for the diagram
# itself, and a table view is shown as a table only by it: the table
# and matrix forms (markdown, csv, tsv) are not renderers sysml-view
# offers. Without draw.io's export the drawio rendering is shown as
# the source it is.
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
      # "dot" from PATH. drawio_cmd is draw.io's export command, which
      # draws a drawio rendering as SVG; "" runs "drawio" from PATH.
      # Only the dot renderer needs dot for the diagram itself, and only
      # the dot renderer shows a table; without drawio_cmd the drawio
      # rendering is its source.
      attr_writer :dot
      attr_writer :drawio_cmd

      # procs is the host's runner of the two program renders: it answers
      # layout_dot(dot_text) -> svg, and export_drawio(xml) -> svg or nil
      # (the source listing, MC-21). It is how an engine that cannot run
      # programs renders views at all — WASM Ruby in the extension — and
      # how a host elsewhere runs its programs its own way. nil runs the
      # programs here (Open3), the command line's way.
      attr_writer :procs

      def initialize(model:, dot: "", drawio_cmd: "drawio", procs: nil)
        @model = model
        @dot = dot
        @drawio_cmd = drawio_cmd
        @procs = procs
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
      # named renderer (Macros.renderers): dot as render does, drawio as
      # SVG drawn by draw.io's export, mermaid, plantuml and d2 as their
      # source, for the page to draw or show. A view the renderer is not
      # written in fails with the renderer's message; no other form is
      # written in its place.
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
      # dot is laid out as SVG, drawio is exported as SVG by draw.io,
      # the others answer their source. The dot renderer also shows a
      # table view, from its data form: a table is refused a diagram
      # form, and only the data says that the view is one. The other
      # renderers write graph views only, so a table or matrix view
      # fails with the renderer's message.
      def render_now(qn, renderer, form)
        raise Error, "no model to render views from" unless @model

        begin
          rv = @model.render_view(qn, form: form)
        rescue Client::CallError => e
          rv = nil
          err = e
        end
        if rv && !rv.text.empty?
          return diagram(rv.text) if renderer == Macros::RendererDOT
          return source(rv.text, renderer) if renderer != Macros::RendererDrawio

          # drawio: an image where draw.io's export runs, the source it
          # is otherwise — the listing is the rendering either way, so
          # a draw.io the machine lacks is no failure (MC-21).
          svg = export_drawio(rv.text)
          if svg
            return Result.new(rendering: Rendering.new(svg: svg, table: nil, source: "", renderer: ""),
                              error: nil)
          end
          return source(rv.text, renderer)
        end
        err = Error.new("the #{renderer} rendering is empty") if err.nil?
        return Result.new(rendering: nil, error: view_message(err, qn)) if renderer != Macros::RendererDOT

        # dot: a table view is refused the diagram form, and only the data
        # form says that the view is one.
        begin
          data = @model.render_view(qn)
        rescue Client::CallError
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

      # layout lays DOT out as SVG with dot -Tsvg, the procs' way when one
      # was given, else the program here.
      def layout(dot_text)
        return @procs.layout_dot(dot_text) if @procs

        program = @dot.empty? ? "dot" : @dot
        run(program, "dot", ["-Tsvg"], dot_text)
      end

      # export_drawio draws a draw.io rendering as SVG, the procs' way
      # when one was given, else with draw.io's export command here, the
      # way the desktop application writes a file out: the rendering to a
      # temporary .drawio, `-x -f svg` into a temporary .svg, the SVG read
      # back and both files deleted. nil when the export cannot run or
      # fails: the rendering is shown as the source it is, and a draw.io
      # the machine lacks is no failure (MC-21).
      def export_drawio(xml)
        return @procs.export_drawio(xml) if @procs

        require "tempfile"
        program = @drawio_cmd.empty? ? "drawio" : @drawio_cmd
        src = Tempfile.create(["sysml-publish", ".drawio"])
        out = Tempfile.create(["sysml-publish", ".svg"])
        src.write(xml)
        src.close
        out.close
        run(program, "drawio", ["-x", "-f", "svg", "-o", out.path, src.path])
        svg = File.read(out.path)
        svg.empty? ? nil : svg
      rescue Error
        nil
      ensure
        [src, out].each do |f|
          next unless f
          f.close unless f.closed?
          File.delete(f.path) if File.exist?(f.path)
        end
      end

      # view_message is a rendering the service refused, in the macro's
      # words: the service's own message, naming the view when the
      # service's does not.
      def view_message(err, qualified_name)
        return err unless err.is_a?(Client::CallError)

        msg = err.details
        msg = "#{qualified_name}: #{msg}" unless msg.start_with?(qualified_name)
        Error.new(msg) # the macro reports the message alone: no cause to keep
      end

      # run runs the program with stdin and returns its stdout. A program
      # that cannot be started is an error naming it; one that fails is
      # an error of what it wrote to stderr — every non-empty line,
      # joined with "; ", the informative first among them kept: Graphviz
      # writes "Error: Layout type: … not recognized" and only then the
      # generic "Layout was not done.  Missing layout plugins?", and a
      # last-line rule would name the misleading one.
      def run(program, label, argv, stdin = nil)
        require "open3"
        opts = stdin.nil? ? {} : { stdin_data: stdin }
        out, err, status = Open3.capture3(program, *argv, **opts)
        return out if status.success?

        raise Error, "#{label}: #{stderr_reason(err, program, status)}"
      rescue Errno::ENOENT, Errno::EACCES => e
        raise Error, "cannot run #{label}: #{e.message}"
      end

      # stderr_reason is what a failing program wrote to stderr, its
      # non-empty lines with the command's own "name: " prefix stripped,
      # joined with "; " — or the exit status when it wrote nothing.
      # The extension's renderer bridge answers the same (EX-10).
      def stderr_reason(stderr, program, status)
        lines = stderr.strip.split("\n").map { |l| l.strip.delete_prefix("#{program}: ") }.reject(&:empty?)
        return status.to_s if lines.empty?

        lines.join("; ")
      end

      # stderr_reason is what a failing program wrote to stderr, its
      # non-empty lines with the command's own "name: " prefix stripped,
      # joined with "; " — or the exit status when it wrote nothing.
      # The extension's renderer bridge answers the same (EX-10).
      def stderr_reason(stderr, program, status)
        lines = stderr.strip.split("\n").map { |l| l.strip.delete_prefix("#{program}: ") }.reject(&:empty?)
        return status.to_s if lines.empty?

        lines.join("; ")
      end
    end

    # NoPrograms is the procs of an engine that runs no programs: WASM
    # Ruby, the extension's engine, has no fork and no exec. dot's layout
    # fails with the way out; drawio's export is refused (nil), which
    # leaves the drawio rendering the source it is — the machine lacks no
    # draw.io here, the engine runs nothing (MC-21's fallback is the
    # answer either way).
    class NoPrograms
      def layout_dot(_dot_text)
        raise Error, "dot is unavailable: this engine runs no programs; " \
                     "render the dot views with the command line's -dot"
      end

      def export_drawio(_xml)
        nil
      end
    end
  end
end
