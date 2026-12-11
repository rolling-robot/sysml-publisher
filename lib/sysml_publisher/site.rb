# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

require "erb"
require "fileutils"
require "json"

module SysmlPublisher
  # Site lays a rendered page tree (Render) out as a static HTML site and
  # writes it to the site folder (PT-1, PT-5, SB-1..8, CLI-4). The
  # template takes fully-prepared values: every plain field arrives
  # HTML-escaped (Go's html/template escaped them at execution), and the
  # trusted markup — the title's HTML, the page bodies, the sidebar — is
  # written as it is, since it came from Asciidoctor's secure mode.
  module Site
    # Marker is the file a generated site folder carries, so a later run
    # knows it may replace the folder (CLI-4) without risking a folder the
    # user made.
    Marker = ".sysml-publish"

    # LandingTitle is the site title when none is configured (CFG-4),
    # shown on the landing page, in the sidebar and after the page title
    # in the tab.
    LandingTitle = "Model documentation"

    # Options are the site's settings from the config file: the title
    # (CFG-4) and the URL the site is published under (CFG-5), both
    # optional.
    Options = Data.define(:title, :base_url) do
      def self.empty
        new(title: "", base_url: "")
      end
    end

    # Template is the page layout, read once.
    Template = ERB.new(File.read(File.expand_path("templates/page.html.erb", __dir__)))

    # Site is a rendered site: file contents by slash-separated path
    # relative to the site folder.
    class S
      # warnings are the macro warnings as their reported lines
      # ("<location>: <page>: <macro>: <message>"); macro_warnings are the
      # same warnings with their fields kept apart (MC-7), for a receiver
      # that logs or groups them without parsing.
      attr_reader :files, :warnings, :macro_warnings

      def initialize
        @files = {}
        @warnings = []
        @macro_warnings = []
      end

      # write replaces the contents of the site folder dir with the site
      # (CLI-4). An existing folder is replaced only when it is empty or
      # carries Marker from a previous run. The folder itself is kept —
      # only its contents are cleared — so a folder mounted in a container
      # (a mount point cannot be unlinked) and the operator's permissions
      # on it survive a run.
      def write(dir)
        entries = self.class.check_replaceable(dir)
        entries.each do |e|
          FileUtils.rm_rf(File.join(dir, e))
        rescue StandardError => e
          raise Error, "clearing the previous site: #{e.message}"
        end
        @files.each do |name, data|
          p = File.join(dir, name)
          FileUtils.mkdir_p(File.dirname(p), mode: 0o755)
          File.write(p, data, mode: "wb")
        end
      end

      # check_replaceable answers the entries of a folder dir this tool
      # may replace (CLI-4): one that does not exist, is empty, or carries
      # Marker from a previous run; [] when there is nothing to clear.
      def self.check_replaceable(dir)
        unless Dir.exist?(dir)
          return []
        end
        entries = Dir.children(dir)
        return [] if entries.empty?

        if File.file?(File.join(dir, Marker))
          entries
        else
          raise Error, "refusing to replace a folder this tool did not create: #{dir} is not empty and has no #{Marker} file"
        end
      end
    end

    module_function

    # render renders t (Render.tree) and lays it out as a site (layout).
    # logger and views are Render::Options' logger and views.
    def render(tree:, logger: nil, views: nil, options:, macros: [])
      res = Render.tree(tree, Render::Options.new(logger:, pages: nil, views:, macros:))
      layout(res, options)
    end

    # layout lays out res as a site: a page per page of the tree in its
    # folder (PT-1), with the tree as a sidebar on every page (SB-1..3),
    # the landing page (PT-5), the stylesheets, the table-sorting script
    # (SB-4) and Marker. Links between pages are the tree's relative
    # ones, so res must be rendered with pages nil. o gives the site's
    # title (CFG-4) and base URL (CFG-5).
    def layout(res, o)
      title = o.title.empty? ? LandingTitle : o.title
      s = S.new
      res.warnings.each do |w|
        s.warnings << w.to_s
        s.macro_warnings << w
      end
      l = Layout.new(res.tree, res.pages, title, o.base_url)
      l.page(s, res.tree.root)
      res.tree.pages.each { |n| l.page(s, n) }
      assets = File.expand_path("assets", __dir__)
      %w[asciidoctor.css layout.css sort.js sidebar.js].each do |name|
        s.files["assets/#{name}"] = File.read(File.join(assets, name))
      end
      # The mermaid.js asset goes with the site only when a page shows a
      # figure (MC-25); a site without figures carries no megabytes.
      s.files["assets/mermaid.min.js"] = File.read(File.join(assets, "mermaid.min.js")) if l.mermaid
      # The icon fonts go with the site only when an element shows a
      # sidebar icon in them (SB-7, SB-8), with their licence beside them.
      # Material Icons is the default the fallback names, so a site with
      # any icon carries it; Material Symbols only when a page shows one.
      if l.icons
        %w[material-icons.woff2 material-icons.LICENSE].each do |name|
          s.files["assets/#{name}"] = File.read(File.join(assets, name))
        end
      end
      if l.symbols
        %w[material-symbols.woff2 material-symbols.LICENSE].each do |name|
          s.files["assets/#{name}"] = File.read(File.join(assets, name))
        end
      end
      s.files[Marker] = "Generated by sysml-publish; this folder is replaced on every run.\n"
      s.files["site.json"] = manifest(res)
      s
    end

    # manifest is the site's machine-readable description (PT-7), for a
    # host that syncs an editor with the preview: the landing page's
    # path, and one entry per page in tree order, each with the page's
    # element (qualified or positional name), its element name, its URL
    # path from the site root (href), and — when the body was found in
    # the model files — the location (file, line) of its first
    # representation, by the machinery that places macro warnings
    # (MC-19). Segments of href are escaped the way the pages' links
    # escape theirs, so href is the path a web server serves the page
    # at under the site's root.
    def manifest(res)
      pages = res.tree.pages.map do |n|
        e = { element: n.qualified_name, name: n.name, href: href_of(n) }
        if (loc = res.locations[n])
          e[:file] = loc[0]
          e[:line] = loc[1]
        end
        e
      end
      JSON.generate(generatedAt: Time.now.utc.strftime("%Y-%m-%dT%H:%M:%SZ"),
                    landing: "index.html", pages: pages)
    end

    # href_of is a page's URL path from the site root: its folder's
    # segments, escaped as the pages' links escape theirs, and
    # index.html.
    def href_of(n)
      segs = n.dir.split("/").map { |s| Tree::Tree.escape_segment(s) }
      segs.empty? ? "index.html" : "#{segs.join('/')}/index.html"
    end

    # Layout writes the pages of a rendered tree.
    class Layout
      attr_reader :mermaid, :icons, :symbols

      def initialize(t, pages, title, base_url)
        @t = t
        @pages = pages
        @title = title
        @base_url = base_url
        @mermaid = false # whether any page so far shows a figure (MC-25)
        @icons = false   # whether any sidebar item shows an icon (SB-7)
        @symbols = false # whether any shows an icon in Material Symbols (SB-8)
      end

      # file is where node n's page is written.
      def self.file(n)
        n.dir.empty? ? "index.html" : "#{n.dir}/index.html"
      end

      # canonical is a page's absolute URL under base_url (CFG-5): the
      # base URL with the page's folder appended. Its segments are escaped
      # the way the pages' links escape theirs, so the URL is the one a
      # web server serves the page at.
      def self.canonical(base_url, dir)
        return "" if base_url.empty?

        u = base_url.delete_suffix("/")
        unless dir.empty?
          dir.split("/").each do |seg|
            u += "/" + Tree::Tree.escape_segment(seg)
          end
        end
        "#{u}/"
      end

      # page renders node n's page into s.
      def page(s, n)
        root = @t.root
        # The path from the current page up to the root: the branches on
        # it are the sidebar's open ones (SB-6).
        on_path = {}
        p = n
        while p
          on_path[p] = true
          p = p.parent
        end
        v = {}
        v[:assets_href] = Tree::Tree.href(n, root).sub(/index\.html\z/, "") + "assets/"
        v[:home_href] = Tree::Tree.href(n, root)
        v[:current_attr] = n.equal?(root) ? ' aria-current="page"' : ""
        v[:site_title] = escape(@title)
        v[:nav_html] = nav(n, on_path, root.children)
        if n.equal?(root)
          t = Render::Title.plain(@title)
          v[:title_html] = t.html
          v[:title_tab] = escape(@title)
          v[:landing_p] = "      <p>Select an element in the page tree.</p>\n"
        else
          pg = @pages[n]
          raise Error, "#{n.qualified_name} was not rendered" if pg.nil?

          v[:title_html] = pg.title.html
          v[:title_tab] = "#{pg.title.text} — #{escape(@title)}"
          v[:landing_p] = ""
          v[:own_html] = pg.own
          v[:inherited_html] = pg.inherited
        end
        v[:canonical_link] = canonical_link(n)
        v[:mermaid_script] = mermaid_script(n)
        v[:qualified_name_p] = qualified_name_p(n)
        v[:empty_p] = empty_p(n)
        v[:own_html] ||= []
        v[:inherited_html] ||= []
        s.files[self.class.file(n)] = Template.result_with_hash(v: v)
        v # for tests to inspect
      end

      def canonical_link(n)
        c = self.class.canonical(@base_url, n.dir)
        c.empty? ? "" : "<link rel=\"canonical\" href=\"#{escape(c)}\">\n"
      end

      def mermaid_script(n)
        if mermaid_page?(n)
          @mermaid = true
          href = Tree::Tree.href(n, @t.root).sub(/index\.html\z/, "")
          "<script src=\"#{href}assets/mermaid.min.js\" defer></script>\n"
        else
          ""
        end
      end

      def qualified_name_p(n)
        (!n.equal?(@t.root) && !n.unnamed) ? "      <p class=\"qualified-name\">#{escape(n.qualified_name)}</p>\n" : ""
      end

      def empty_p(n)
        (!n.equal?(@t.root) && !n.documented?) ?
          "      <p class=\"empty-page\">This element has no AsciiDoc representation. See the pages below it in the tree.</p>\n" : ""
      end

      # mermaid_page? is whether the page shows a figure (MC-25): one of
      # its representations carries one; the marker is the pre the macro
      # writes, which no other part of a page's text is.
      def mermaid_page?(n)
        pg = @pages[n]
        return false if pg.nil?

        (pg.own + pg.inherited).any? { |body| body.include?('<pre class="mermaid">') }
      end

      # nav is the sidebar items of the children of nodes, as HTML. An
      # item shows its page's icon before the title (SB-7, SB-8); a
      # branch — an item with children — is collapsible (SB-6), its
      # server default open when it holds the current page's path, and
      # its site path is the key the browser remembers the state by.
      def nav(current, on_path, nodes)
        return "" if nodes.empty?

        out = +"<ul>\n"
        nodes.each do |c|
          pg = @pages[c]
          title = pg ? pg.title.text : ""
          cls = c.documented? ? "" : ' class="empty"'
          icon_html = icon_html(c)
          if c.children.empty?
            out << "<li#{cls}>#{anchor(current, c, icon_html, title)}\n"
            out << nav(current, on_path, c.children)
            out << "</li>\n"
          else
            out << "<li#{cls}><details data-branch=\"#{escape(c.dir)}\"#{' open' if on_path[c]}><summary>"
            out << anchor(current, c, icon_html, title)
            out << "</summary>\n"
            out << nav(current, on_path, c.children)
            out << "</details></li>\n"
          end
          if c.icon
            @icons = true
            @symbols = true if c.icon.font == Icon::MaterialSymbolsFont
          end
        end
        out << "</ul>\n"
        out
      end

      # anchor is one sidebar item's link, its icon and title inside. The
      # title text is escaped already (it is Title#text).
      def anchor(current, c, icon_html, title)
        out = +"<a href=\"#{Tree::Tree.href(current, c)}\""
        out << ' aria-current="page"' if c.equal?(current)
        out << ">#{icon_html}#{title}</a>"
        out
      end

      # icon_html is a nav item's icon: a span of the icon's classes, in
      # the font family and colour the tree checked, or the fallback
      # glyph, aria-hidden because the title follows (SB-7, SB-8).
      def icon_html(c)
        return "" unless c.icon

        style = self.class.icon_style(c.icon)
        "<span class=\"#{self.class.icon_class(c.icon)}\" aria-hidden=\"true\"#{style.empty? ? "" : " style=\"#{escape(style)}\""}>#{c.icon.glyph}</span>"
      end

      # icon_class is a nav item's icon's classes: the icon font the
      # glyph is shown in — Material Icons (the stylesheet's default for
      # icon-font), Material Symbols, or a family the model names — or
      # the fallback's, in no icon font (SB-7, SB-8).
      def self.icon_class(icon)
        case icon.font
        when Icon::MaterialSymbolsFont then "icon icon-symbols"
        when "" then "icon icon-fallback"
        else "icon icon-font"
        end
      end

      # icon_style is a nav item's icon as a style attribute value: the
      # font family the model named, when the site does not ship it, and
      # the colour, both checked by the tree so they cannot leave their
      # declarations (SB-7, SB-8); "" when the icon needs no style of its
      # own.
      def self.icon_style(icon)
        decls = []
        decls << "font-family: #{icon.font}" if icon.font != "" && !Icon.shipped?(icon.font)
        decls << "color: #{icon.color}" unless icon.color.empty?
        decls.join("; ")
      end

      # escape is the HTML escaping of a plain value; the markup the
      # renderer produced (Title#html, the bodies, the sidebar HTML built
      # here) is written as it is.
      def self.escape(s)
        Macros.escape(s)
      end

      def escape(s)
        self.class.escape(s)
      end
    end
  end
end
