# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

module SysmlPublisher
  module Macros
    # Fig is the block macro sysml-fig::[<element>][], replaced, when the
    # target is an interface or a part, by a Mermaid figure of it (MC-25):
    # an interface's figure shows the parts on its ends and the parts
    # between them and their common ancestor, each end's feature, and one
    # edge per pair of ends; a part's figure shows its owned ports, and,
    # for every connection they are on, the other ends' features and their
    # owner parts. The figures are drawn by the site's mermaid.js in the
    # look of OpenSysML's Mermaid interconnection form. Without a target
    # the page's element is used; a target is read as sysml-name reads it
    # (MC-8, MC-15). A resolvable target that is neither an interface nor
    # a part is written out as the macro text, no warning raised. The
    # figure draws exactly what the ends' chains pass through; the model
    # is read the way sysml-ifaces reads it, the connections indexed once
    # for every page (MC-3).
    Fig = "sysml-fig"

    # FigRole is the role of the block a figure is put in, for styling.
    FigRole = "sysml-fig"

    # AttrFig is the attribute of the block a figure is put in: the
    # qualified name of the element the figure is of. As links are anchor
    # nodes (AttrLink) and a view an image block (AttrView), a figure is a
    # pass block the document's converter writes verbatim; a converter for
    # another output can tell the figure by AttrFig and take its Mermaid
    # source from MermaidText.
    AttrFig = "sysml-fig"

    # AttrMermaid is the attribute of the block a figure is put in: the
    # figure's Mermaid source, for an output that renders Mermaid itself.
    AttrMermaid = "sysml-mermaid"

    def self.register_fig(reg)
      Registry.register_block(reg.ad_registry, reg.env, Fig, [], nil,
                              lambda do |c|
                                id, name = c.element.id, c.element.qualified_name
                                unless c.target.empty?
                                  id = Names.name_target(c.target, c.element, c.e)
                                  name = c.e.names.qualified_name(id)
                                end
                                meta = c.model.props(id).element.metaclass
                                t =
                                  if meta == "InterfaceUsage"
                                    ends = Macros.connector_ends(c.e, id)
                                    c.e.figure(name, id, ends)
                                  elsif Ports.part_like?(meta)
                                    c.e.part_figure(name, id, meta)
                                  else
                                    # A resolvable target that is neither
                                    # an interface nor a part: the macro
                                    # written out, no warning (MC-25).
                                    return Figures.fig_echo(c.parent, c.macro)
                                  end
                                Figures.fig_block(c.parent, c.e.fig_links(c.page.id, t))
                              end)
    end

    # FigNode is one drawn element of a figure: a part drawn as a box (a
    # Mermaid subgraph) or a feature drawn as a stadium node, with what is
    # drawn inside it.
    class FigNode
      attr_accessor :id, :href, :children
      attr_reader :elem, :kind, :name, :box

      def initialize(elem:, kind:, name:, box:)
        @elem = elem   # the model element's id
        @kind = kind   # the notation keyword: «part», «port», ...
        @name = name   # the element's name (Unnamed when it has none)
        @box = box     # a part: drawn as a box
        @id = ""       # the Mermaid id, n0, n1, ...
        @href = ""     # the link to the element's page, "" when there is none
        @children = []
      end
    end

    # FigTree is one figure: of, the qualified name of the element it is
    # of; roots, the drawn elements whose parent is the top of the figure
    # (the ends' common ancestor for an interface, the part's box with the
    # parts beside it for a part); edges, one per pair of ends for a
    # two-ended connection, one per end into the interface's node for one
    # with more.
    FigTree = Data.define(:of, :roots, :edges)

    module Figures
      module_function

      # fig_echo is the macro written out: a resolvable target that is
      # neither an interface nor a part leaves the text of the macro call
      # where it was, no warning.
      def fig_echo(parent, macro)
        Asciidoctor::Block.new(parent, :pass, content_model: :raw,
                                              source: %(<p class="#{FigRole}-text">#{Macros.escape(macro)}</p>))
      end

      # fig_block is a figure as a pass block: its content the Mermaid
      # source in a pre of class mermaid, which the site's mermaid.js
      # draws; the attributes carry the source (AttrMermaid) and what the
      # figure is of (AttrFig), for an output that writes figures its own
      # way.
      def fig_block(parent, t)
        text = Mermaid.mermaid_figure(t)
        content = %(<div class="#{FigRole}"><pre class="mermaid">#{Macros.escape(text)}</pre></div>)
        Asciidoctor::Block.new(parent, :pass, content_model: :raw, source: content,
                                              attributes: { AttrFig => t.of,
                                                            AttrMermaid => text,
                                                            "role" => FigRole })
      end

      # mermaid_text is the Mermaid source of a figure sysml-fig put in,
      # for a converter that renders Mermaid itself: n is the pass block,
      # carrying AttrFig. nil for any other node.
      def mermaid_text(node)
        return nil unless node.attr(AttrFig, nil, false).is_a?(String)

        node.attr(AttrMermaid, nil, false)
      end
    end
  end
end

# The figures. The model is read the way sysml-ifaces reads it; these
# methods live on the rendering's env, which carries the caches the reads
# share (MC-3).
module SysmlPublisher
  module Macros
    class Env
      # figure is the figure of one interface: its tree of drawn elements,
      # each end's feature, and the edges. ends are the interface's ends,
      # source first, as connector_ends reads them. An interface with more
      # than two ends is drawn as a node of its own, the ends' features
      # joining it one edge each; two ends join directly.
      def figure(iface, id, ends)
        t = FigTree.new(of: iface, roots: [], edges: [])
        raise Error, "has #{ends.length} ends; a figure needs at least two" if ends.length < 2

        # Each end's chain: the owners of its leaf feature, outermost
        # first, then the leaf itself. Two ends' chains share their start,
        # which is where the common ancestor is.
        leaf = []
        chains = []
        ends.each do |end_|
          if end_.path.empty?
            n = end_.name
            n = "<unnamed>" if n.empty?
            raise Error, "end #{n} connects nothing"
          end
          leaf << end_.path.last
          chains << Macros.owners(self, leaf.last) + [leaf.last]
        end
        common, ok = Figures.common_ancestor(chains)
        raise Error, "the ends' parts have no common ancestor; a figure needs them under one owner" unless ok

        # The drawn elements are the chains cut at the common ancestor:
        # one node per element, the common ancestor the outermost, drawn
        # whatever it is, for the frame of the figure. A package further
        # down a chain is not drawn — an interconnection shows no
        # namespaces — so what it owns stands where the package would have
        # stood. Every chain shares its start with the first, and the
        # common ancestor is the deepest of what they share, so it sits at
        # the same index of every chain; cutting there leaves the common
        # ancestor first.
        k = chains[0].index(common)
        chains = chains.map { |chain| chain[k..] }

        by_id = {}      # model id → node
        parent_of = {}  # a chain element's predecessor, by model id
        order = []
        chains.each do |chain|
          prev = ""
          chain.each do |cid|
            n = by_id[cid]
            if n.nil?
              meta = m.props(cid).element.metaclass
              if meta == "Package" && cid != common
                parent_of[cid] = prev
                prev = cid # not drawn: its members stand where it would
                next
              end
              n = FigNode.new(elem: cid, kind: "«#{Figures.keyword(meta)}»",
                              name: names.name(cid),
                              box: Ports.part_like?(meta) || cid == common)
              by_id[cid] = n
              parent_of[cid] = prev
              order << n
            end
            prev = cid
          end
        end

        # More than two ends: the interface is drawn as a node of its own,
        # the ends' features joining it one edge each.
        iface_node = nil
        if ends.length > 2
          iface_node = FigNode.new(elem: id, kind: "«interface»", name: names.name(id), box: false)
          order << iface_node
        end
        order.each_with_index { |n, i| n.id = "n#{i}" }

        # What a drawn element is nested in: its nearest drawn ancestor
        # that holds things, a part box; the top of the figure for one
        # whose ancestors are all packages or features. The interface's
        # node is placed after, by its owners.
        order.each do |n|
          next if n.equal?(iface_node)

          p = parent_of[n.elem]
          loop do
            if p.nil? || p.empty?
              t.roots << n
              break
            end
            box = by_id[p]
            if box&.box
              box.children << n
              break
            end
            p = parent_of[p]
          end
        end
        if iface_node
          # The interface is drawn where the model owns it: inside its
          # nearest drawn box ancestor, the frame included, else the top
          # of the figure.
          own = Macros.owners(self, id)
          placed = false
          own.reverse_each do |oid|
            b = by_id[oid]
            next unless b&.box

            b.children << iface_node
            placed = true
            break
          end
          t.roots << iface_node unless placed
        end
        if iface_node
          # One edge per end, the end's feature joining the interface's
          # node; two ends on the same feature draw one edge.
          seen = {}
          ends.each_index do |i|
            a = by_id[leaf[i]]
            next if a.nil? || seen[a.id]

            seen[a.id] = true
            t.edges << [a.id, iface_node.id]
          end
        else
          # One edge per pair of ends, joining the end features. An edge
          # whose ends are the same feature is not drawn: Mermaid draws no
          # loop.
          ends.each_index do |i|
            ((i + 1)...ends.length).each do |j|
              a, b = by_id[leaf[i]], by_id[leaf[j]]
              next if a.nil? || b.nil? || a.id == b.id

              t.edges << [a.id, b.id]
            end
          end
        end
        t
      end

      # part_figure is the figure of one part: the part's box with its
      # owned ports drawn inside, and, for every connection its ports are
      # on, each end of it: an end whose path references one of the part's
      # ports anchors at that port's node; another end's leaf feature
      # draws inside a box for its immediate owner, the owner beside the
      # part's box, or inside it when the model owns it there. A
      # connection with more than two ends is drawn as a node of its own,
      # the ends joining it one edge each; two ends join directly, as the
      # interface's figure draws. An end that connects nothing draws no
      # node and no edge.
      def part_figure(name, part, meta)
        t = FigTree.new(of: name, roots: [], edges: [])
        root = FigNode.new(elem: part, kind: "«#{Figures.keyword(meta)}»",
                           name: names.name(part), box: true)
        by_id = { part => root } # model id → the node drawn for it
        order = [root]           # the nodes in drawing order
        parent_of = {}           # where a node nests, node or nil: the top
        new_node = lambda do |cid, box|
          n = by_id[cid]
          next n if n

          mc = m.props(cid).element.metaclass
          n = FigNode.new(elem: cid, kind: "«#{Figures.keyword(mc)}»",
                          name: names.name(cid), box: box)
          by_id[cid] = n
          order << n
          n
        end
        ports = Ports.ports_of(m, part)
        raise Error, "has no ports; a figure needs at least one" if ports.empty?

        port_set = ports.to_h { |p| [p, true] }
        ports.each do |p|
          n = new_node.call(p, false)
          parent_of[n] = root
        end
        cons = connections_through(part, ports)
        # The nodes are created first and placed after, so a chain that
        # passes through a box another end creates later is still placed
        # inside it. pend holds each node with the owners chain its place
        # walks.
        pend = []      # [node, chain] pairs
        anchored = []  # per connection: the nodes its ends anchor at
        conn_nodes = [] # per connection: the connection's node, nil when
                        # its two ends join directly
        cons.each do |con|
          anchors = []
          con.ends.each do |end_|
            next if end_.path.empty? # connects nothing

            if (pid = Figures.end_port(end_.path, port_set))
              anchors << by_id[pid]
              next
            end
            chain = Macros.owners(self, end_.path.last)
            next if chain.empty? # a top-level feature: no owner to draw it in

            obox = new_node.call(chain.last, true)
            leaf = end_.path.last
            leaf_box = Ports.part_like?(m.props(leaf).element.metaclass)
            lnode = new_node.call(leaf, leaf_box)
            pend << [obox, chain[0...-1]] << [lnode, chain]
            anchors << lnode
          end
          # More than two ends: the connection is drawn as a node of its
          # own at the top of the figure, the ends joining it one edge
          # each. Not in parent_of, so the assembly below makes it a root.
          if anchors.length > 2
            n = FigNode.new(elem: con.id, kind: "«#{Figures.keyword(con.meta)}»",
                            name: names.name(con.id), box: false)
            order << n
            conn_nodes << n
          else
            conn_nodes << nil
          end
          anchored << anchors
        end
        place = lambda do |n, chain|
          next if n.equal?(root)

          chain.reverse_each do |aid|
            a = by_id[aid]
            next unless a&.box

            parent_of[n] = a
            break
          end
          # no drawn ancestor: the top of the figure, beside the part's box
        end
        pend.each { |(n, chain)| place.call(n, chain) }
        t.roots << root
        order[1..].each do |n|
          next if conn_nodes.include?(n) # the connection's node is placed below, by its owners

          p = parent_of[n]
          if p
            p.children << n
          else
            t.roots << n
          end
        end
        # A connection's node is drawn where the model owns it: inside its
        # nearest drawn box ancestor, the part's box included, else the
        # top of the figure.
        conn_nodes.each do |cn|
          next if cn.nil?

          own = Macros.owners(self, cn.elem)
          placed = false
          own.reverse_each do |oid|
            b = by_id[oid]
            next unless b&.box

            b.children << cn
            placed = true
            break
          end
          t.roots << cn unless placed
        end
        order.each_with_index { |n, i| n.id = "n#{i}" }
        anchored.each_with_index do |anchors, k|
          cn = conn_nodes[k]
          if cn
            # One edge per end, the anchor joining the connection's node;
            # two ends on the same anchor draw one edge.
            seen = {}
            anchors.each do |a|
              next if seen[a.id]

              seen[a.id] = true
              t.edges << [a.id, cn.id]
            end
            next
          end
          anchors.each_with_index do |a, i|
            ((i + 1)...anchors.length).each do |j|
              next if a.id == anchors[j].id

              t.edges << [a.id, anchors[j].id]
            end
          end
        end
        t
      end

      # fig_links sets each drawn node's href: the link from the page the
      # figure is drawn on to the node element's page, empty when the
      # element is the page's own or has no page (MC-18).
      def fig_links(page, t)
        walk = lambda do |nodes|
          nodes.each do |n|
            if n.elem != page
              href, ok = href(page, n.elem)
              n.href = href if ok
            end
            walk.call(n.children)
          end
        end
        walk.call(t.roots)
        t
      end
    end

    module Figures
      module_function

      # end_port is the first of ports an end's path references, nil when
      # it references none.
      def end_port(path, ports)
        path.find { |id| ports[id] }
      end

      # common_ancestor is the deepest element every chain passes through:
      # the chains are outermost first, so it is the last element their
      # shared start holds. ok is false when they share none.
      def common_ancestor(chains)
        i = 0
        while i < chains[0].length
          id = chains[0][i]
          break if chains[1..].any? { |c| i >= c.length || c[i] != id }

          i += 1
        end
        [i.zero? ? "" : chains[0][i - 1], i.positive?]
      end

      # keyword is the notation keyword of a metaclass, as OpenSysML
      # writes it in a rendering: part of PartUsage, port of PortUsage;
      # the Usage or Definition suffix and the capitalisation go.
      def keyword(metaclass)
        metaclass.delete_suffix("Definition").delete_suffix("Usage").downcase
      end
    end
  end
end

# The Mermaid figure of an interface (MC-25): a flowchart written in the
# look of OpenSysML's Mermaid interconnection form. The style constants
# below pin what that writer's frontmatter states (OpenSysML internal/ir/
# view/mermaid.go, writeMermaidFrontmatter, at the commit go.mod pins):
# white fills, thin #181818 lines, Helvetica. The layout is ELK (mermaid
# 12's own), which places a box's contents below all of its title's lines;
# the look classic and the classDefs pin the Pilot's white-on-#181818 on
# top of the theme a mermaid version defaults to. If OpenSysML restyles
# its writer, copy the frontmatter again.
module SysmlPublisher
  module Macros
    module Mermaid
      CONFIG = <<~CONFIG
        config:
          fontFamily: "Helvetica, Arial, sans-serif"
          theme: base
          look: classic
          layout: elk
          securityLevel: loose
          themeCSS: ".edgeLabel rect { opacity: 1 !important; } .cluster-label .nodeLabel { text-align: center; } .cluster-label a, .nodeLabel a { color: #2156a5; text-decoration: underline; cursor: pointer; } .cluster-label a:hover, .nodeLabel a:hover { color: #1d4b8f; }"
          themeVariables:
            fontFamily: "Helvetica, Arial, sans-serif"
            fontSize: "14px"
            primaryColor: "#FFFFFF"
            secondaryColor: "#FFFFFF"
            tertiaryColor: "#FFFFFF"
            background: "#FFFFFF"
            primaryBorderColor: "#181818"
            primaryTextColor: "#000000"
            lineColor: "#181818"
            textColor: "#000000"
            noteBkgColor: "#FEFFDD"
            noteBorderColor: "#181818"
            noteTextColor: "#000000"
            clusterBkg: "#FFFFFF"
            clusterBorder: "#181818"
            edgeLabelBackground: "#FFFFFF"
      CONFIG

      # The classDefs the figure states, so its boxes and its stadium
      # nodes draw in the Pilot's white-on-#181818 whatever the theme and
      # look a mermaid version fills from.
      BOX_CLASS = "classDef figbox fill:#FFFFFF,stroke:#181818,color:#000000\n"
      PORT_CLASS = "classDef figport fill:#FFFFFF,stroke:#181818,color:#000000\n"

      module_function

      # mermaid_figure is the Mermaid source of a figure: the style
      # frontmatter, a flowchart with a subgraph per part box (containment
      # nested), a stadium node per end feature, and one thick edge per
      # pair of ends, the way OpenSysML draws a connection. The figure
      # carries no title: the page names the interface. A node whose
      # element has a page carries the link in its label (MC-18): mermaid
      # takes no click on a subgraph, and the label is where the link
      # reads as the object's name.
      def mermaid_figure(t)
        b = +"---\n"
        b << CONFIG
        b << "---\n%% #{t.of} — interconnection figure\n"
        b << "flowchart LR\n"
        boxes = []
        ports = []
        write = lambda do |nodes, indent|
          nodes.each do |n|
            if n.box
              boxes << n.id
              b << %(#{indent}subgraph #{n.id} [#{label(n.kind, n.name, n.href)}]\n)
              b << "#{indent}  direction LR\n"
              write.call(n.children, "#{indent}  ")
              b << "#{indent}end\n"
            else
              ports << n.id
              b << "#{indent}#{n.id}(#{label(n.kind, n.name, n.href)})\n"
            end
          end
        end
        write.call(t.roots, "  ")
        t.edges.each_with_index do |edge, i|
          b << "  #{edge[0]} === #{edge[1]}\n"
          b << "  linkStyle #{i} stroke-width:3px\n"
        end
        unless boxes.empty?
          b << BOX_CLASS
          b << "class #{boxes.join(',')} figbox\n"
        end
        unless ports.empty?
          b << PORT_CLASS
          b << "class #{ports.join(',')} figport\n"
        end
        b
      end

      # fig_label is a node's or box's label text: the keyword line in
      # italics and, when the element has a name, the name in bold on a
      # line under it.
      def fig_label(kind, name)
        text = "*#{kind}*"
        text << "\n**#{name}**" unless name.empty?
        text
      end

      # mermaid_string is text as a Mermaid string: a markdown string
      # ("`…`", written inside the double quotes every Mermaid string is
      # written in) when text holds nothing a markdown string cannot — a
      # backtick, a double quote, <, > or & — else a double-quoted string
      # with the text HTML-escaped and the newline a <br/>. A box's and a
      # stadium's label are the same string; a subgraph's title carries it
      # in [..], a stadium's in (..).
      def mermaid_string(text)
        if text.match?(/[`"&<>]/)
          "\"#{html_escape_label(text)}\""
        else
          "\"`#{text}`\""
        end
      end

      # label is a drawn element's label: linked, when href is not empty,
      # to the element's page. The link is in the label's HTML
      # (securityLevel loose lets mermaid render it): the name line
      # becomes an anchor, and an unnamed element's keyword line is the
      # anchor's text. The keyword line keeps its markdown italics; the
      # newline stays a literal one. Every character a label's HTML or
      # Mermaid string reads — a backtick included, which would end the
      # markdown string — is escaped, so the backtick form always holds.
      def label(kind, name, href)
        return mermaid_string(fig_label(kind, name)) if href.empty?

        esc = ->(text) { Macros.escape(text).gsub("`", "&#96;").gsub("&quot;", "&#34;") }
        content = if name.empty?
                    %(<a href="#{esc.(href)}"><em>#{esc.(kind)}</em></a>)
                  else
                    %(*#{kind}*\n<a href="#{esc.(href)}"><strong>#{esc.(name)}</strong></a>)
                  end
        "\"`#{content}`\""
      end

      # html_escape_label escapes a label for a double-quoted Mermaid
      # string: the characters HTML reads, the double quote included, and
      # the newline as a line break.
      def html_escape_label(text)
        text = text.gsub("&", "&amp;").gsub("<", "&lt;").gsub(">", "&gt;")
        text = text.gsub('"', "&quot;")
        text.gsub("\n", "<br/>")
      end
    end
  end
end
