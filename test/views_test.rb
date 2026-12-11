# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# Views::InProcess through the real stack: testdata/views rendered by the
# Service. Only the diagram runs Graphviz's dot, and a test that lays one
# out is skipped where it is not installed.
require_relative "test_helper"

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
      # renders and a diagram is named as failing to run.
      def test_a_table_needs_no_program
        v = InProcess.new(model: @model, dot: "/nonexistent/dot")
        r = v.render("V::partsTable")
        assert_equal 6, r.table.length

        err = assert_raises(Error) do
          v.render("V::sys::interfaces")
        end
        assert err.message.start_with?("cannot run dot: "), err.message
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
