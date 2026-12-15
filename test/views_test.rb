# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# Views::InProcess through the real stack: testdata/views rendered by the
# Service. Only the diagram runs Graphviz's dot, and a test that lays one
# out is skipped where it is not installed.
require_relative "test_helper"

require "fileutils"
require "tempfile"

module SysmlPublisher
  module Views
    class InProcessTest < Minitest::Test
      def setup
        @model = ModelFolder.new(dir: File.join(Minitest::Test::FIXTURES, "views"),
                                 api: Servicetest.api).load
      end

      def teardown
        @model.close rescue nil
      end

      def need_dot
        skip "dot is not installed" unless system("dot", "-V", out: File::NULL, err: File::NULL)
      end

      # A diagram as the view's SVG.
      def test_the_diagram
        need_dot
        r = InProcess.new(model: @model).render("V::sys::interfaces")
        assert_includes r.svg, "<svg"
        assert_includes r.svg, "<title>V::sys::interfaces</title>"
        assert_nil r.table
        assert_empty r.source
      end

      # A table view's rows: its header, then one row per member of sys.
      def test_the_table
        r = InProcess.new(model: @model).render("V::partsTable")
        assert_equal [
          ["Element", "Kind", "Type", "Declared in"],
          ["V::sys::x", "part", "Box", ""],
          ["V::sys::y", "part", "Box", ""],
          ["V::sys::i", "interface", "", ""],
          ["V::sys::interfaces", "view", "", ""],
          ["V::sys::unrendered", "view", "", ""]
        ], r.table
        assert_nil r.svg
      end

      # A view the service refuses fails with its message, naming the view.
      def test_a_refused_view
        err = assert_raises(Error) do
          InProcess.new(model: @model).render("V::sys")
        end
        assert_equal "V::sys: not a view", err.message
      end

      # Only a diagram needs a program: with no dot to run, a table still
      # renders and a diagram is named as failing to run. The message is
      # the CLI's own, and the bridge's (EX-10): the system error's
      # phrase and the command as given.
      def test_a_table_needs_no_program
        v = InProcess.new(model: @model, dot: "/nonexistent/dot")
        r = v.render("V::partsTable")
        assert_equal 6, r.table.length

        err = assert_raises(Error) do
          v.render("V::sys::interfaces")
        end
        assert_equal "cannot run dot: No such file or directory - /nonexistent/dot", err.message
      end

      # A layout engine that runs and fails names its own reason, its
      # last stderr line: here Graphviz's own word for an unknown layout.
      # The extension's renderer bridge answers the same message (MC-21,
      # EX-10), so the preview's warning is the command line's.
      def test_a_failing_engine_names_its_reason
        stub = File.join(Dir.mktmpdir, "dot")
        File.write(stub, "#!/bin/sh\necho 'Error: Layout type: \"neato\" not recognized' >&2\nexit 1\n")
        FileUtils.chmod("+x", stub)
        err = assert_raises(Error) do
          InProcess.new(model: @model, dot: stub).render("V::sys::interfaces")
        end
        assert_equal 'dot: Error: Layout type: "neato" not recognized', err.message
      ensure
        FileUtils.remove_entry(File.dirname(stub)) if stub && File.exist?(File.dirname(stub))
      end

      # A program that writes several stderr lines keeps them all, the
      # informative first among them: Graphviz's two errors for an
      # unknown layout — "Layout was not done.  Missing layout plugins?"
      # is the generic second, and a last-line rule named only it.
      def test_a_failing_engine_keeps_its_lines
        stub = File.join(Dir.mktmpdir, "dot")
        File.write(stub, <<~SH)
          #!/bin/sh
          echo 'Error: Layout type: "neato" not recognized. Use one of: dot' >&2
          echo 'Error: Layout was not done.  Missing layout plugins?' >&2
          exit 2
        SH
        FileUtils.chmod("+x", stub)
        err = assert_raises(Error) do
          InProcess.new(model: @model, dot: stub).render("V::sys::interfaces")
        end
        assert_equal 'dot: Error: Layout type: "neato" not recognized. Use one of: dot; ' \
                     "Error: Layout was not done.  Missing layout plugins?", err.message
      ensure
        FileUtils.remove_entry(File.dirname(stub)) if stub && File.exist?(File.dirname(stub))
      end

      # MC-21, CLI-8: a drawio rendering is an image, drawn by the drawio
      # command -drawio names. A stub export (writes an SVG, whatever it
      # is asked to export) proves the path: the rendering carries the
      # stub's SVG, no source.
      def test_drawio_draws_an_image
        stub = File.join(Dir.mktmpdir, "drawio")
        File.write(stub, <<~SH)
          #!/bin/sh
          # The stub export: writes a fixed SVG beside the -o argument.
          out=""
          prev=""
          for a in "$@"; do
            if [ "$prev" = "-o" ]; then out="$a"; fi
            prev="$a"
          done
          printf '<svg xmlns="http://www.w3.org/2000/svg"><title>stub drawio</title></svg>' > "$out"
        SH
        FileUtils.chmod("+x", stub)
        r = InProcess.new(model: @model, drawio_cmd: stub).render_with("V::sys::interfaces", "drawio")
        assert_includes r.svg, "<title>stub drawio</title>"
        assert_empty r.source
      ensure
        FileUtils.remove_entry(File.dirname(stub)) if stub && File.exist?(File.dirname(stub))
      end

      # Without a drawio the machine lacks, the drawio rendering is the
      # source it is: no failure, the listing the page showed before.
      def test_drawio_without_the_program_is_its_source
        v = InProcess.new(model: @model, drawio_cmd: "/nonexistent/drawio")
        r = v.render_with("V::sys::interfaces", "drawio")
        assert_nil r.svg
        assert_includes r.source, "<mxfile"
        assert_equal "drawio", r.renderer
      end

      # The service-written renderers need no program at all: mermaid is
      # the source the page's mermaid.js draws, plantuml and d2 the source
      # shown as a listing (MC-21). They render with no procs either way —
      # this is the path the preview's engine takes (EX-9).
      def test_the_source_renderers_need_no_program
        %w[mermaid plantuml d2].each do |renderer|
          r = InProcess.new(model: @model, procs: NoPrograms.new)
                        .render_with("V::sys::interfaces", renderer)
          assert_nil r.svg, renderer
          assert_equal renderer, r.renderer
          refute_empty r.source, renderer
        end
      end

      # NoPrograms, the procs of an engine that runs no programs (WASM
      # Ruby, the extension's): dot's layout fails naming the way out, and
      # the drawio rendering is the source it is — no failure, the
      # listing (MC-21); a table still renders, needing no program.
      def test_no_programs
        v = InProcess.new(model: @model, procs: NoPrograms.new)

        err = assert_raises(Error) do
          v.render("V::sys::interfaces")
        end
        assert_equal "dot is unavailable: this engine runs no programs; " \
                     "render the dot views with the command line's -dot",
                     err.message

        r = v.render_with("V::sys::interfaces", "drawio")
        assert_nil r.svg
        assert_includes r.source, "<mxfile"

        assert_equal 6, v.render("V::partsTable").table.length
      end

      # Renderings are kept, failures included, so a view shown on several
      # pages is rendered once (MC-3).
      def test_the_renderings_are_kept
        v = InProcess.new(model: @model)
        first = v.render("V::partsTable")
        assert_same first.table, v.render("V::partsTable").table
        first.table.clear
        assert_empty v.render("V::partsTable").table
      end

      # A renderer the view is not written in fails with the renderer's
      # message, naming the view (the wording is the service's).
      def test_a_table_view_refuses_a_graph_renderer
        err = assert_raises(Error) do
          InProcess.new(model: @model).render_with("V::partsTable", "mermaid")
        end
        assert err.message.start_with?("V::partsTable"), err.message
      end
    end
  end
end
