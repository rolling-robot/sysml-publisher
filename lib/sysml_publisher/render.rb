# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

require "asciidoctor"

module SysmlPublisher
  # Render converts the representations of a page tree with the original
  # Ruby Asciidoctor and titles its pages (PG-3, PG-8..10, MC-3): what
  # every output needs, whatever it writes the pages to. The HTML site
  # (Site) lays the result out as files; another output can take the same
  # result.
  module Render
    # DoctitleRx is a document title line, `= Text` (Asciidoctor's
    # AtxSectionTitleRx at level 0): the title a representation body may
    # lead with, which becomes the page's title (PG-10).
    DoctitleRx = /^=[ \t]+\S/

    # Options are how the tree renders.
    Options = Data.define(:logger, :pages, :views, :macros) do
      # logger receives debug records (page durations) and Asciidoctor's
      # own messages, with the page and model location; nil logs nothing.
      # pages decides the macros' links between pages (MC-18); nil uses
      # the tree's relative links (Tree::Tree#href), as in the HTML site.
      # views renders the views sysml-view shows (MC-21); nil leaves every
      # sysml-view a failure (MC-19). macros names the Ruby files of the
      # user's own macros (CLI-10), each evaluated with the macros'
      # registry as its context after the built-ins are registered (MC-35).
      def self.defaults
        new(logger: nil, pages: nil, views: nil, macros: [])
      end
    end

    # Title is a page title: HTML for the page heading, which may carry
    # inline markup, and text, without markup, for places that take plain
    # text (a browser tab, the sidebar). text is HTML-escaped already.
    Title = Data.define(:html, :text) do
      def suffixed(n)
        Title.new(html: "#{html}-#{n}", text: "#{text}-#{n}")
      end

      # plain_title is the title s, which has no markup.
      def self.plain(s)
        escaped = Macros.escape(s)
        new(html: escaped, text: escaped)
      end
    end

    # Page is a page's title and converted representations: its own, then
    # the inherited ones, nearest first (PG-7). An empty ancestor page
    # (PG-6) has a title and no representations.
    Page = Data.define(:title, :own, :inherited)

    # Result is a rendered page tree.
    class Result
      attr_reader :tree, :pages, :warnings, :locations

      def initialize(tree)
        @tree = tree
        @pages = {} # node => Page; the root (the landing page, PT-5) has none
        @warnings = [] # the macros' warnings, each once per page and macro
        @locations = {} # node => [file, line], where the page's first representation is (PT-7)
      end
    end

    # tree converts the representations of every page of t, on every page
    # that shows them, since macros may render them differently per page
    # (MC-3), then titles the pages. A macro that fails leaves a
    # placeholder on its page and a warning, and rendering goes on
    # (MC-19); only a rendering bug raises.
    def self.tree(t, options)
      logger = options.logger
      pages = options.pages || t
      res = Result.new(t)
      r = Renderer.new(t, pages, res, logger)

      # One warning per page and macro (MC-7): a macro written twice on a
      # page, or shown there by two representations, warns once; every
      # page that shows it warns on its own. Macros warn while a
      # representation is converted, so the warning is placed in that one
      # (MC-19).
      seen = {}
      env = r.env
      warn = lambda do |w|
        key = [w.page, w.macro]
        next if seen[key]

        seen[key] = true
        if r.current && w.location.empty?
          w = w.with(location: r.sources.locate(r.current, w.macro))
        end
        res.warnings << w
      end

      reg = Asciidoctor::Extensions.create
      registry = Macros.register(reg, model: t.model, pages:, warn:)
      # The user's macros file (CLI-10): evaluated with the registry as
      # its context, after the built-ins and before the views (MC-35).
      Array(options.macros).each { |path| Macros.load_file(path, registry) }
      # The host's view renderer renders the views sysml-view shows
      # (MC-21); nil leaves every sysml-view a failure.
      registry.set_views(options.views) if options.views
      r.registry = reg
      # Asciidoctor's own messages go to the rendering's logger as they
      # happen (CLI-6); the gem keeps one global logger behind
      # LoggerManager.
      Asciidoctor::LoggerManager.logger = AsciidocLog.new(r, logger) if logger

      # Titles come from the converted bodies, so convert all bodies
      # first.
      bodies = {}
      t.pages.each do |n|
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        bodies[n] = r.body(n)
        next unless logger

        logger.debug("page converted", element: n.qualified_name,
                     representations: n.own.length + n.inherited.length,
                     duration: Renderer.duration(started))
      end
      assign_titles(t.root, bodies, res.pages)
      # The pages' model locations for the site manifest (PT-7): the
      # first representation of each page (own first, then inherited,
      # the page order PG-2 shows them in) where it sits in the model
      # files, by the same machinery that places macro warnings (MC-19).
      # start_of caches by representation id, so representations shared
      # by several pages are located once.
      t.pages.each do |n|
        rep = (n.own + n.inherited).first
        next unless rep

        start = r.sources.start_of(rep)
        res.locations[n] = [start[:file], start[:line]] unless start[:line].zero?
      end
      res
    end

    # assign_titles makes the pages of the children of parent, then of
    # their children. A page takes its document title, or untitled-N when
    # its representations have none (PG-8); an empty ancestor page takes
    # its element's name (PG-6). A title a sibling already has gets a -N
    # suffix (PG-9).
    def self.assign_titles(parent, bodies, pages)
      untitled = 0
      taken = {}
      parent.children.each do |c|
        b = bodies[c]
        title =
          if !c.documented?
            Title.plain(c.name)
          elsif b&.doc_title
            b.doc_title
          else
            untitled += 1
            Title.plain("untitled-#{untitled}")
          end
        if taken[title.text]
          i = 2
          i += 1 while taken[title.suffixed(i).text]
          title = title.suffixed(i)
        end
        taken[title.text] = true
        pages[c] = Page.new(title:, own: b ? b.own : [], inherited: b ? b.inherited : [])
        assign_titles(c, bodies, pages)
      end
    end

    # Renderer converts one page tree.
    class Renderer
      attr_reader :sources, :env
      attr_accessor :registry, :current, :current_page

      def initialize(t, pages, res, logger)
        @t = t
        @pages = pages
        @res = res
        @logger = logger
        @sources = Sources.new(t.model.files)
        @current = nil    # the representation being converted
        @current_page = nil # the page it is converted for
        @registry = nil
      end

      # env is the macros' env, made by the registration; the renderer
      # needs it for links.
      def env
        @env ||= Macros::Env.new(@t.model, @pages, ->(w) {})
      end

      # body is a page's converted representations, and the document title
      # of the first of them that has one (PG-8).
      class Body
        attr_accessor :doc_title
        attr_reader :own, :inherited

        def initialize
          @own = []
          @inherited = []
          @doc_title = nil
        end
      end

      def body_new
        Body.new
      end

      def body(n)
        b = Body.new
        n.own.each { |rep| b.own << convert(n, rep, b) }
        n.inherited.each { |rep| b.inherited << convert(n, rep, b) }
        b
      end

      # body_of is the representation's body as Asciidoctor loads it: the
      # model's text, with a blank line inserted after the document title
      # when content follows it directly. Asciidoctor's header parse
      # reads the line after a doctitle as author metadata (the author
      # line an AsciiDoc document header may carry), so a macro or a
      # paragraph written directly under the title is swallowed and never
      # rendered. An attribute entry after the title stays header
      # metadata, as Asciidoctor reads one. The insertion moves the
      # body's lines by one, which Sources#line_of takes into account,
      # so warnings keep their places (MC-19).
      def body_of(rep)
        lines = rep.body.split("\n", -1)
        # The title is the body's first content line, after the blanks,
        # comments and attribute entries a document header may lead with.
        i = 0
        i += 1 while i < lines.length &&
                      (lines[i].strip.empty? || lines[i].start_with?("//") ||
                       (lines[i].start_with?(":") && lines[i] =~ Asciidoctor::AttributeEntryRx))
        return rep.body if i >= lines.length - 1 || lines[i] !~ DoctitleRx

        next_line = lines[i + 1]
        # A blank line, or an attribute entry: header metadata either
        # way, left where it is. Anything else after the title is
        # content, separated from it. (A revision line is not spared:
        # Asciidoctor's own check matches nearly every line, and the
        # representations' bodies carry no document revisions.)
        return rep.body if next_line.strip.empty? || next_line.start_with?(":")

        # The blank line the header needs, and what it moved.
        @sources.inserted(rep, 1)
        lines.insert(i + 1, "")
        lines.join("\n")
      end

      # convert converts rep as shown on the page of n, which macros may
      # refer to. The first document title found becomes the page title
      # and is left out of the body; the titles of later representations
      # stay in theirs (PG-10).
      def convert(n, rep, b)
        attrs = { Macros::AttrElement => n.id }
        attrs["showtitle"] = "" if b.doc_title
        @current = rep
        @current_page = n
        doc = Asciidoctor.load(body_of(rep), backend: "html5", header_footer: false,
                               safe: :secure, attributes: attrs, extension_registry: @registry)
        out = doc.convert
        @current = nil
        @current_page = nil
        if b.doc_title.nil? && doc.header?
          # Both are Asciidoctor output: the converted title, and the same
          # title with its markup removed.
          html = doc.doctitle
          text = doc.doctitle(sanitize: :plain)
          b.doc_title = Title.new(html:, text:) unless text.to_s.strip.empty?
        end
        out
      rescue StandardError => e
        owner = @t.by_id[rep.owner] || Struct.new(:qualified_name).new(rep.owner)
        raise Error, "converting the representation of #{owner.qualified_name} on the page of #{n.qualified_name}: #{e.message}"
      end

      def self.duration(from)
        d = Process.clock_gettime(Process::CLOCK_MONOTONIC) - from
        "#{(d * 1000).round(2)}ms"
      end
    end

    # AsciidocLog routes Asciidoctor's own messages to the run's logger
    # (CLI-6): without it, Asciidoctor writes raw lines to stderr, outside
    # the log's format. The record goes to the logger at the message's
    # severity, as "asciidoc: <message>" with the page's element and,
    # when the message carries a line, the model's file:line — Asciidoctor
    # counts the body's lines, which OpenSysML keeps, so the line maps
    # through Sources#line_of. An inherited representation's message is
    # logged on each page that shows it. They are not Result#warnings.
    #
    # Asciidoctor logs through Ruby's Logger shape — a message hash as the
    # progname argument, the location inside the hash — so this logger has
    # no log device and routes each record in add itself. (A device is no
    # good here anyway: Ruby 3.4's Logger gives @logdev nil for IO::NULL,
    # which drops every message.)
    class AsciidocLog < Logger
      def initialize(renderer, run_logger)
        @renderer = renderer
        @run_logger = run_logger
        super(nil)
      end

      def add(severity, message = nil, progname = nil, &block)
        return true if severity < level

        # Asciidoctor logs many of its messages in block form (every
        # message_with_context call, the reference notices): the message is
        # in the block, and message and progname arrive nil. Take the
        # block's value as the record, so its text and location survive.
        hash = message || progname || (block.call if block)
        text = hash.is_a?(Hash) ? (hash[:text] || hash["text"] || "").to_s : hash.to_s
        kw = {}
        kw[:element] = @renderer.current_page.qualified_name if @renderer.current_page
        if hash.is_a?(Hash) && (sl = (hash[:source_location] || hash["source_location"]))
          line = sl.respond_to?(:lineno) ? sl.lineno : (sl[:line] || sl["line"])
          location = renderer_line(line)
          kw[:location] = location unless location.empty?
        end
        @run_logger.public_send((Logger::SEV_LABEL[severity] || "ANY").downcase,
                                "asciidoc: #{text}", **kw)
        true
      end

      private

      # renderer_line is where line n (1-based) of the representation
      # being converted is in the model, file:line; empty when the
      # representation is not found or n is outside the body.
      def renderer_line(n)
        return "" unless @renderer.current && n

        @renderer.sources.line_of(@renderer.current, n)
      end
    end

    # Sources finds where representations and the macros in them are
    # written in the model files, for warnings (MC-19). The model gives no
    # source positions (AGENTS.md §13, 15), so a representation is found
    # by its text: the first place in the files, in parse order, where
    # its lines appear in sequence. OpenSysML strips a body's
    # indentation, so lines are compared without the whitespace around
    # them.
    class Sources
      def initialize(files)
        @files = files
        @lines = {}   # a file's lines, trimmed; nil when unreadable
        @start = {}   # by representation id
        @inserted = {} # by representation id: lines the renderer added to its body
      end

      # inserted records that the renderer gave Asciidoctor n more lines
      # than rep's body has, inserted before its content (the blank line
      # after a title, MC-19's line_of): Asciidoctor counts the body's
      # lines as the renderer gives them, and line_of maps them back.
      def inserted(rep, n)
        @inserted[rep.id] = (@inserted[rep.id] || 0) + n
        nil
      end

      # locate is where the macro written as macro is in rep, file:line:
      # the line of its first use in the body, or the body's first line
      # when the macro is not in it (a macro in a doc that sysml-doc
      # inserted). It is empty when the representation is not found.
      def locate(rep, macro)
        start = start_of(rep)
        return "" if start[:line].zero?

        line = start[:line]
        # The macro as written up to its attributes: its name and target.
        prefix = macro
        if (i = prefix.rindex("["))
          prefix = prefix[0..i]
        end
        body_lines(rep.body).each_with_index do |l, i|
          if l.include?(prefix)
            line += i
            break
          end
        end
        "#{start[:file]}:#{line}"
      end

      # line_of is where line n (1-based) of rep's body, as Asciidoctor
      # counts the body's lines, is in the model, file:line; empty when
      # the representation is not found or n is outside the body.
      def line_of(rep, n)
        start = start_of(rep)
        # Asciidoctor counts the lines the renderer inserted (the blank
        # after a title) and the body's leading blank lines; take both
        # out to land on the body's line in the model.
        n -= @inserted[rep.id].to_i
        # start is the body's first non-blank line; Asciidoctor counts the
        # blank lines before it too.
        n -= leading_blank_lines(rep.body)
        return "" if start[:line].zero? || n < 1 || n > body_lines(rep.body).length

        "#{start[:file]}:#{start[:line] + n - 1}"
      end

      # leading_blank_lines counts the blank lines before body's first
      # non-blank one.
      def leading_blank_lines(body)
        n = 0
        body.split("\n", -1).each do |l|
          break if l.strip != ""

          n += 1
        end
        n
      end

      # start_of is where rep's body starts in the model files, found
      # once.
      def start_of(rep)
        @start[rep.id] ||= find(rep.body)
      end

      # find is where body starts in the model files.
      def find(body)
        want = body_lines(body)
        return { file: "", line: 0 } if want.empty?

        @files.each do |f|
          lines = @lines[f]
          if lines.nil?
            lines = begin
              File.readlines(f, chomp: true).map(&:strip)
            rescue StandardError
              []
            end
            @lines[f] = lines
          end
          lines.each_index do |i|
            return { file: f, line: i + 1 } if matches?(lines, i, want)
          end
        end
        { file: "", line: 0 }
      end

      # body_lines are the lines of a representation body, trimmed, from
      # its first non-blank line.
      def body_lines(body)
        lines = body.sub(/\s+\z/, "").split("\n", -1)
        lines.shift while !lines.empty? && lines[0].strip.empty?
        lines.map(&:strip)
      end

      # matches? reports whether the body lines are the comment body
      # written at src[i:]: the body opens right after a /* (on its first
      # line, or ending the last non-blank line before it), closes right
      # before a */ (on its last line, or starting the next non-blank
      # line), and every line between is the body's, whitespace aside.
      # Text elsewhere, such as a // note quoting a macro, is not a body.
      def matches?(src, i, body)
        return false if i + body.length > src.length

        last = body.length - 1
        body.each_with_index do |want, j|
          line = src[i + j]
          if j.zero?
            if (k = line.index("/*"))
              line = line[(k + 2)..].strip
            elsif !non_blank(src, i, -1).end_with?("/*")
              return false
            end
          end
          if j == last
            if (k = line.rindex("*/"))
              line = line[0...k].strip
            elsif !non_blank(src, i + j, 1).start_with?("*/")
              return false
            end
          end
          return false if line != want
        end
        true
      end

      # non_blank is the first non-blank line of src from i in direction
      # step (-1 before, +1 after), not counting src[i]; empty when there
      # is none.
      def non_blank(src, i, step)
        k = i + step
        while k >= 0 && k < src.length
          return src[k] if src[k] != ""

          k += step
        end
        ""
      end
    end
  end
end
