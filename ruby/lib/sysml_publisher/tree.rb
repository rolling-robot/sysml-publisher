# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

require "uri"

module SysmlPublisher
  # Tree decides which elements of a model get pages, what each page shows,
  # and where it is written (PG-1..7, PT-1..6, SB-7). It finds them by
  # querying the model for its textual representations, then growing the
  # tree from their owners: the elements that inherit them, and the owners
  # of both up to the top of the model (DS-4).
  module Tree
    # UnnamedName stands in for the name of an element without one, wherever
    # its name is shown, page title included (PG-5).
    UnnamedName = "Unnamed"

    # Rep is an AsciiDoc textual representation.
    Rep = Data.define(:id, :owner, :body)

    # Node is one page of the site, or the site root.
    class Node
      attr_accessor :id, :name, :unnamed, :qualified_name, :dir, :own, :inherited,
                    :icon, :parent, :children

      def initialize(id: "", name: "", unnamed: false, qualified_name: "", dir: "")
        @id = id
        @name = name
        @unnamed = unnamed
        @qualified_name = qualified_name
        @dir = dir
        @own = []
        @inherited = []
        @icon = nil
        @parent = nil
        @children = []
      end

      # documented? reports whether the element has representations of its
      # own or inherited ones; other nodes are empty ancestor pages (PG-6).
      def documented?
        !own.empty? || !inherited.empty?
      end
    end

    # Tree is the page tree of a model.
    class Tree
      attr_accessor :model, :root, :pages, :by_id, :warnings

      def initialize(model)
        @model = model
        @root = nil
        @pages = []   # every node but the root, in pre-order
        @by_id = {}   # a page by element id
        @warnings = []
      end

      # href is the link, relative to the page of element from, to the page
      # of element to, both by id; ok is false when either has no page. It
      # makes the tree the macros' Pages (macros.Pages).
      def href(from, to)
        f, d = by_id[from], by_id[to]
        return nil unless f && d

        [self.class.href(f, d), true]
      end

      def self.href(from, to)
        src, dst = segments(from.dir), segments(to.dir)
        common = 0
        common += 1 while common < src.length && common < dst.length && src[common] == dst[common]
        out = +"../" * (src.length - common)
        dst[common..].each do |seg|
          out << URI::DEFAULT_PARSER.escape(seg, /[^A-Za-z0-9_.~\-]/).gsub("+", "%2B")
          out << "/"
        end
        out << "index.html"
        out
      end

      def self.segments(dir)
        dir.empty? ? [] : dir.split("/")
      end

      # escape_segment escapes one folder segment for a URL, as the pages'
      # links escape theirs (PathEscape's safe set, + as %2B).
      def self.escape_segment(seg)
        URI::DEFAULT_PARSER.escape(seg, /[^A-Za-z0-9_.~\-]/).gsub("+", "%2B")
      end
    end

    # build computes the page tree of model:
    #
    #  1. query the textual representations; the owners of the AsciiDoc ones
    #     are documented (others are skipped with a warning, PG-4);
    #  2. query the usages and definitions, and keep those that inherit an
    #     AsciiDoc representation (PG-7);
    #  3. keep every owner of a documented element up to the top of the
    #     model (PG-6), and nothing else (PT-4);
    #  4. lay the kept elements out as the model's containment tree, in
    #     declaration order, and give each a folder (PT-1, PT-6).
    def self.build(model:)
      t = Tree.new(model)
      b = Builder.new(model, t)
      b.collect_reps
      b.collect_inherited
      b.collect_ancestors
      t.root = Node.new
      model.tops.each { |top| b.add(t.root, top) }
      b.walk(t.root)
      b.resolve_icons
      t
    end

    # Builder walks the model to decide the pages (the Go builder analog).
    class Builder
      def initialize(model, t)
        @m = model
        @t = t
        @reps = Hash.new { |h, k| h[k] = [] }     # AsciiDoc reps by owner id
        @inherited_of = {}                        # the reps each usage or definition inherits
        @keep = {}                                # the elements that get a page
        @icons = {}                               # each element's own Publisher annotation (SB-7)
      end

      # is_asciidoc reports whether a representation's language is AsciiDoc.
      def self.is_asciidoc(language)
        %w[adoc asciidoc].include?(language.to_s.downcase)
      end

      def collect_reps
        @m.query(Client.query(where: Client.instance_of("TextualRepresentation"))).each do |e|
          r = @m.representation(e.id)
          unless Builder.is_asciidoc(r.language)
            owner = @m.qualified_name(r.owner)
            @t.warnings << "#{owner}: skipped representation in language #{r.language.inspect}"
            next
          end
          @reps[r.owner] << Rep.new(id: r.id, owner: r.owner, body: r.body)
          @keep[r.owner] = true
        end
      end

      # collect_inherited finds the usages and definitions that inherit
      # AsciiDoc representations: no query asks "what specializes X" across
      # subsetting and redefinition (AGENTS.md §13), so each one's generals
      # are followed. A satisfy usage is skipped: it asserts its requirement
      # rather than documenting it, and would otherwise take a page of its
      # own showing the requirement's skeleton, reached through the
      # reference the shorthand writes (`satisfy req;`); its relationships
      # are the requirement macros' to show, on the requirement's page
      # (PG-7).
      def collect_inherited
        @m.query(Client.query(where: Client.instance_of("Usage", "Definition"))).each do |e|
          next if e.type == "SatisfyRequirementUsage"

          id = element_id(e)
          reps = inherited(id)
          if reps.any?
            @inherited_of[id] = reps
            @keep[id] = true
          end
        end
      end

      # element_id is the element id of an element a query returned, which
      # names it by qualified or positional name.
      def element_id(e)
        @m.props(e.id, "owner").element.id
      end

      # inherited are the representations owned by the elements id
      # specializes, directly or transitively, nearest first, each once.
      def inherited(id)
        out = []
        seen_rep = {}
        visited = { id => true }
        queue = @m.generals(id)
        until queue.empty?
          g = queue.shift
          next if visited[g]

          visited[g] = true
          @reps[g].each do |r|
            next if seen_rep[r.id]

            seen_rep[r.id] = true
            out << r
          end
          queue.concat(@m.generals(g))
        end
        out
      end

      # collect_ancestors keeps the owners of every documented element, up
      # to the root namespace, which is not a page.
      def collect_ancestors
        @keep.keys.each do |id|
          loop do
            owner = @m.owner(id)
            break if owner.id.empty? || (owner.metaclass == "Namespace" && root?(owner.id))
            break if @keep[owner.id] # its owners are kept already, or will be

            @keep[owner.id] = true
            id = owner.id
          end
        end
      end

      # root? reports whether a namespace is a file's root namespace: one
      # with no owner.
      def root?(id)
        @m.owner(id).id.empty?
      rescue Model::NoSuchElementError
        false
      end

      # add adds a node for the kept element e under parent, and below it
      # nodes for its kept members, in declaration order.
      def add(parent, e)
        return unless @keep[e.id]

        name = @m.name(e.id)
        qn = @m.qualified_name(e.id)
        n = Node.new(id: e.id, name: name.empty? ? UnnamedName : name,
                     unnamed: name.empty?, qualified_name: qn, dir: "")
        n.own = @reps[e.id]
        n.inherited = @inherited_of[e.id] || []
        n.parent = parent
        parent.children << n
        @m.members(e.id).each { |child| add(n, child) }
      end

      # walk assigns folders in pre-order and records pages and warnings.
      def walk(parent)
        used = {}
        unnamed = 0
        parent.children.each do |n|
          if n.unnamed
            unnamed += 1
            seg = format("unnamed-%d", unnamed)
            @t.warnings << "#{n.qualified_name}: element has no name; its page is titled #{UnnamedName.inspect}"
          else
            seg = self.class.segment(n.name)
          end
          seg = self.class.unique(seg, used)
          n.dir = parent.dir.empty? ? seg : "#{parent.dir}/#{seg}"
          @t.pages << n
          @t.by_id[n.id] = n
          walk(n)
        end
      end

      # segment makes a name usable as one folder name on any filesystem.
      def self.segment(name)
        s = name.chars.map { |r|
          r.ord < 0x20 || r.ord == 0x7f || "/\\:*?\"<>|".include?(r) ? "_" : r
        }.join.strip
        s = "_#{s}" if s.empty? || s.start_with?(".")
        s
      end

      # unique returns seg, or seg with a numeric suffix when a sibling
      # already took it, so two pages never share a folder.
      def self.unique(seg, used)
        candidate = seg
        i = 2
        while used[candidate.downcase]
          candidate = "#{seg}-#{i}"
          i += 1
        end
        used[candidate.downcase] = true
        candidate
      end

      def resolve_icons
        @t.pages.each { |n| n.icon = icon(n.id) }
      end

      # icon is the icon of the nearest Publisher annotation: the element's
      # own, else that of the nearest element it specializes (PG-7's walk,
      # breadth first). An annotation that binds no icon is passed over, so
      # icon and iconColor always come from the same annotation.
      def icon(id)
        visited = {}
        queue = [id]
        until queue.empty?
          cur = queue.shift
          next if visited[cur]

          visited[cur] = true
          next unless @m.contains?(cur)
          # A standard-library element is not the model's: it carries no
          # annotation of the model's, and reading one makes OpenSysML
          # build its library document's element form, seconds long (§13, 13).

          ic = own_icon(cur)
          return ic if ic

          queue.concat(@m.generals(cur))
        end
        nil
      end

      # own_icon is the icon the element's own Publisher annotation asks
      # for, nil when it carries none or the annotation binds no icon. It
      # is read once per element, so a warning about the annotation is
      # reported once, naming the element that carries it (MC-19).
      def own_icon(id)
        return @icons[id] if @icons.key?(id)

        vals, ok = @m.metadata(id, Icon::PublisherMetadata)
        ic = nil
        if ok
          qn = @m.qualified_name(id)
          ic = icon_of(qn, vals)
        end
        @icons[id] = ic
        ic
      end

      # icon_of is the icon a Publisher annotation binds: its icon
      # attribute, in its iconFontFamily and iconColor. A value that is no
      # use is a warning and the default, never an error (MC-19).
      def icon_of(qualified_name, vals)
        ic = vals["icon"]
        return nil unless ic

        name = ic.text.strip
        return nil if name.empty? && ic.string? # an empty icon asks for none

        font = Icon::MaterialIconsFont
        if (f = vals["iconFontFamily"]) && f.string? && !(v = f.text.strip).empty?
          unless Icon.css_font_family?(v)
            warn_icon(qualified_name, "iconFontFamily #{v.inspect} is not a font family name; using #{Icon::MaterialIconsFont.inspect}")
          else
            font = v unless v == Icon::MaterialIconsFont
          end
        end
        if !ic.string? || name.empty?
          warn_icon(qualified_name, "icon is not a string literal; showing #{Icon::FallbackIcon}")
          return Icon::Glyph.new(glyph: Icon::FallbackIcon, font: "", color: "")
        end
        names, shipped = Icon.shipped_icon_names(font)
        if shipped && !names[name]
          warn_icon(qualified_name, "icon #{name.inspect} is not a #{font} name; showing #{Icon::FallbackIcon}")
          return Icon::Glyph.new(glyph: Icon::FallbackIcon, font: "", color: "")
        end
        color = ""
        if (c = vals["iconColor"]) && c.string? && !(v = c.text.strip).empty?
          if Icon.css_color?(v)
            color = v
          else
            warn_icon(qualified_name, "iconColor #{v.inspect} is not a CSS colour; using the sidebar's")
          end
        end
        Icon::Glyph.new(glyph: name, font: font, color: color)
      end

      def warn_icon(qualified_name, message)
        @t.warnings << "#{qualified_name}: #{message}"
      end
    end
  end
end
