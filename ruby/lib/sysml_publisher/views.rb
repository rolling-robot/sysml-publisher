# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

module SysmlPublisher
  # Views renders views for sysml-view through the service (MC-21). The
  # first pass registers no sysml-view macro, but the CLI wires the host
  # the same way the Go tool does, so stage 7 only fills this in.
  module Views
    # InProcess renders a view in process: the model's RenderView gives a
    # dot diagram, laid out by Graphviz's dot; a table as its rows; or a
    # mermaid, plantuml, d2 or drawio rendering as its source. Only dot
    # needs a program.
    class InProcess
      # The renderers this host serves, for sysml-view's renderer=
      # attribute (MC-21): dot needs the dot program; the others are
      # written as source and need nothing.
      RENDERERS = %w[dot mermaid plantuml d2 drawio].freeze

      attr_reader :model, :dot

      def initialize(model:, dot: "dot")
        @model = model
        @dot = dot
      end

      # render renders the view named by qualified name (MC-21). The
      # first pass does not register sysml-view; this stays for stage 7.
      def render(qualified_name, renderer: "dot")
        raise Error, "sysml-view is not implemented yet (stage 7); the rendering of #{qualified_name.inspect} was asked for"
      end
    end
  end
end
