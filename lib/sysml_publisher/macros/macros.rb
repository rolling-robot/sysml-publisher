# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

require "cgi"
require "asciidoctor"

module SysmlPublisher
  # Macros holds the sysml-* AsciiDoc macros (MC-1..25), which put facts
  # from a SysML v2 model into AsciiDoc text: names, docs, members,
  # metadata, evaluated values. Each macro lives in its own file under
  # macros/; Register adds them all to an Asciidoctor extension registry.
  module Macros
    # AttrElement is the document attribute naming the page's element by
    # id, set by the renderer on every representation it converts (MC-5).
    AttrElement = "sysml-element"

    # AttrLink is the attribute of the anchor nodes macros link with
    # (MC-18): the id of the element whose page the link goes to. A link
    # between pages is an anchor node, converted by the document's
    # converter like any link: html5 writes <a href>, and a converter for
    # another output can tell these links by AttrLink and write its own
    # (Confluence's <ac:link>).
    AttrLink = "sysml-link"

    # FailedRole is the class of the placeholder a failing macro leaves on
    # the page (MC-19), for styling.
    FailedRole = "sysml-failed"

    # Warning is a problem a macro reports while still producing output,
    # such as a value it cannot show, or a macro that failed and left a
    # placeholder (MC-19). Its parts are kept apart so the receiver can
    # tell repeats without parsing the text (MC-7: one warning per page
    # and macro).
    Warning = Data.define(:page, :macro, :message, :location) do
      def self.of(page, macro, message, location = "")
        new(page:, macro:, message:, location:)
      end

      # to_s is the warning as reported: "<location>: <page>: <macro>:
      # <message>", without the location when it is unknown.
      def to_s
        s = +"#{page}: #{macro}: #{message}"
        s = "#{location}: #{s}" unless location.empty?
        s
      end
    end

    # escape is how model text becomes HTML: SysML names may contain <, >
    # and &.
    def self.escape(s)
      CGI.escapeHTML(s)
    end

    # passthrough is AsciiDoc for finished HTML: an inline passthrough,
    # which AsciiDoc substitutions leave alone. Text in list items and
    # table cells goes through substitutions, which would read markup in a
    # name (a*b*). A '+' would end the passthrough early; as a reference
    # it is still a plus.
    def self.passthrough(html)
      "+++#{html.gsub('+', '&#43;')}+++"
    end

    # table opens a two-column table of one header row and body rows, the
    # way the parser builds one: the header row is the first body row
    # until the partition, the row count is set with it, and the column
    # widths are assigned at the end. row is called as
    # row.call(section, text, text) with :head for the header and :body
    # for the rest.
    def self.open_table(parent)
      tbl = Asciidoctor::Table.new(parent, {})
      cols = 2.times.map { |i| Asciidoctor::Table::Column.new(tbl, i, {}) }
      tbl.columns.concat(cols)
      row = lambda do |section, name, value|
        cells = [Asciidoctor::Table::Cell.new(cols[0], name, {}),
                 Asciidoctor::Table::Cell.new(cols[1], value, {})]
        # The header is a body row until the partition moves it to the
        # head, exactly as the parser's rows are.
        tbl.rows.body << cells
        section
      end
      finish = lambda do
        tbl.has_header_option = true
        tbl.send :partition_header_footer, {}
        tbl.attributes["colcount"] = tbl.columns.size
        tbl.assign_column_widths
      end
      [tbl, row, finish]
    end

    # processor is a Processor instance the macros parse content with:
    # parse_content is a Processor method, and macro bodies run outside
    # one.
    def self.processor
      @processor ||= Asciidoctor::Extensions::Processor.new
    end

    def self.parse_content(parent, content)
      processor.parse_content(parent, content)
    end

    # placeholder_inline is what replaces a failing inline macro (MC-19):
    # the macro as written and what went wrong, escaped, in a span. The
    # text is escaped, so it is written verbatim as a String — inline
    # macro output is not escaped again (macros run after the
    # specialcharacters substitution).
    def self.placeholder_inline(parent, macro, err)
      "<span class=\"#{FailedRole}\">#{escape("#{macro}: #{err.message}")}</span>"
    end

    # placeholder_block is what replaces a failing block macro (MC-19).
    def self.placeholder_block(macro, err)
      "<div class=\"#{FailedRole}\"><p>#{escape("#{macro}: #{err.message}")}</p></div>"
    end

    # optional_target_rx is the pattern of an inline macro whose target is
    # optional, name:[] or name:<target>[]: Asciidoctor's own inline forms
    # take a target always (long) or never (short). A target runs up to
    # "[" without spaces, except inside a quoted segment:
    # name:M::'top speed'[]. A leading backslash escapes the macro, as for
    # every inline macro — and it is part of the match, so the
    # substitutor's escape check sees it.
    def self.optional_target_rx(name)
      /\\?#{Regexp.escape(name)}:((?:'(?:[^'\\]|\\.)*'|[^\s\['])*?)\[(|.*?[^\\])\]/
    end

    # value_macro_rx is Asciidoctor's long inline form with a target that
    # may hold quoted names with spaces: sysml-value:Pump::'top speed'[].
    # The target still ends at the first "[" or space outside quotes.
    def self.value_macro_rx(name)
      /\\?#{Regexp.escape(name)}:((?:'(?:[^'\\]|\\.)*'|[^\s\['])+)\[(|.*?[^\\])\]/
    end

    # written is how a macro is written in warnings and placeholders, from
    # its name, the separator (":" inline, "::" block), its target and
    # attributes. plain_written writes a macro without its attributes:
    # name:target[].
    def self.plain_written(name, sep, target, _attrs)
      "#{name}#{sep}#{target}[]"
    end

    # Register adds every sysml-* macro to an Asciidoctor extension
    # registry (created by the renderer, or by a host for its own
    # conversion). The macros read the model (DS-4), link to the pages
    # pages gives (Href(from, to) or nil to link nothing), report warnings
    # to warn and fail by placeholder (MC-19). model must stay open while
    # the registry converts.
    def self.register(registry, model:, pages:, warn:)
      raise Error, "registering the sysml macros: no model" if model.nil?

      warn ||= ->(w) {}
      env = Env.new(model, pages, warn)
      reg = Registry.new(env)
      reg.register(registry)
      reg
    end

    # Env is what every macro of one rendering shares: the model, the
    # host's pages, and the lookups built on the model, so a name or a
    # metadata def read by one macro is not read again by the next.
    class Env
      attr_reader :m, :pages, :names, :md
      # views is the host's view renderer (Registry#set_views); nil when
      # the host renders none and sysml-view fails.
      attr_accessor :views

      def initialize(model, pages, warn)
        @m = model
        @pages = pages
        @warn = warn
        @names = Names::Index.new(model)
        @md = Metadata::Index.new(model, @names)
        @kinds = nil # the kind index, made on first use (kinds)
        @views = nil
      end

      # render_view renders the view with the named renderer: the default
      # through Views, another through RendererViews (MC-21).
      def render_view(qualified_name, renderer)
        ViewNode.render_view(self, qualified_name, renderer)
      end

      def emit(warning)
        @warn.call(warning)
      end

      # href is the link from the page of element from to the page of
      # element to, and whether there is one: none when to has no page.
      def href(from, to)
        return [nil, false] if @pages.nil?

        @pages.href(from, to)
      end

      # link_to is the HTML text linked, on the page of element from, to
      # the page of element to (MC-18): unlinked when to has no page, when
      # to is from itself, or when the text is empty, which leaves nothing
      # to click.
      def link_to(parent, from, to, text)
        href, ok = href(from, to)
        return text if !ok || from == to || text.empty?

        Registry.link(parent, to, href, text)
      end

      # kinds is the kind index, made on first use: only sysml-member-list
      # with a kind needs it, and it queries the whole model.
      def kinds
        @kinds ||= Kinds::Index.new(@m)
      end

      # fail handles a macro that cannot do its job (MC-7, MC-19): it
      # reports a warning naming the page and the macro, and the caller
      # leaves a placeholder in the macro's place, so the run goes on and
      # every failing page is reported.
      def fail(element, macro, err)
        emit(Warning.of(element.qualified_name, macro, err.message))
        nil
      end

      # filter_verdict is what a filter expression answered for one
      # element: admitted, or kept without a verdict, with the reason
      # (Members::FilterJudge's read). A verdict does not depend on the
      # page showing the element (MC-3), so it is memoized on the env, as
      # a view's rendering is (MC-21), per (element, expression).
      def filter_verdict(id, expr)
        @filter_verdicts ||= {}
        key = [id, expr]
        v = @filter_verdicts[key]
        return v[:keep], v[:unsure], v[:err] if v

        v = evaluate_filter(id, expr)
        @filter_verdicts[key] = v
        [v[:keep], v[:unsure], v[:err]]
      end

      # evaluate_filter evaluates the expression with the element as its
      # subject. The subject is the element's id, which the service reads
      # when it is no qualified name (§13, 6) — no name to construct or
      # resolve. A true or false answer decides; nothing is not true, so
      # it selects nothing; any other answer, like an expression that does
      # not evaluate, is no verdict: the element is kept, and the reason
      # reported.
      def evaluate_filter(id, expr)
        begin
          v = m.evaluate(id, expr)
        rescue Error => e
          return { keep: true, unsure: true, err: e }
        end
        case v
        when true, false
          { keep: v, unsure: false, err: nil }
        when nil, Client::SysValue::Unset, Client::SysValue::Undetermined, Client::SysValue::Null
          { keep: false, unsure: false, err: nil } # nothing is not true, so it selects nothing
        when Array
          if v.empty?
            { keep: false, unsure: false, err: nil }
          else
            { keep: true, unsure: true, err: Error.new("the filter is not boolean-valued: it answers #{v.inspect}") }
          end
        else
          { keep: true, unsure: true,
            err: Error.new("the filter is not boolean-valued: it answers #{v.inspect}") }
        end
      end
    end

    # Element is the element a representation is converted for: the page's
    # element (MC-2), which macros without a target describe.
    Element = Data.define(:id, :qualified_name)

    # Registry registers the built-in macros and the caller's own (MC-20).
    class Registry
      attr_reader :env

      def initialize(env)
        @env = env
      end

      # register adds the macros to the Asciidoctor registry through a
      # Group: Asciidoctor resets a registry on every document's
      # activation and re-activates the groups, so macros registered
      # directly would vanish from the second page on — the Go bridge's
      # ExtensionGroup, for the same reason (MC-4).
      def register(reg)
        @ad_registry = reg
        owner = self
        grp = Class.new(Asciidoctor::Extensions::Group) do
          define_method(:activate) do |registry|
            Macros.register_name(owner)
            Macros.register_short_name(owner)
            Macros.register_qualified_name(owner)
            Macros.register_doc(owner)
            Macros.register_rep(owner)
            Macros.register_derived_from(owner)
            Macros.register_derives(owner)
            Macros.register_satisfied_by(owner)
            Macros.register_satisfies(owner)
            Macros.register_assumptions(owner)
            Macros.register_member_list(owner)
            Macros.register_iface_ends(owner)
            Macros.register_ifaces(owner)
            Macros.register_fig(owner)
            Macros.register_view(owner)
            Macros.register_catalog(owner)
            Macros.register_metadata_table(owner)
            Macros.register_value_table(owner)
            Macros.register_value(owner)
          end
        end
        reg.groups[:sysml] = grp # MC-4: the macros in one group
        self
      end

      # set_views makes v render the views of sysml-view (MC-21). Without
      # it, the macro fails (MC-19). A v that answers render_with too
      # renders the renderer the macro names; another renders the default
      # renderer only.
      def set_views(v)
        @env.views = v
        self
      end

      # inline registers one macro of the caller's own (MC-20): the macro
      # `name:[<target>][attrs]`, its body the block, given a Call. It
      # goes into a group of its own, named after the macro: Asciidoctor
      # resets its registry per document and re-activates the groups with
      # it, so a macro registered directly on the registry would vanish
      # from the second document on (MC-4). rx replaces the default
      # target pattern (optional targets, quoted segments), positional
      # names the positional attributes, written is the macro as written
      # in warnings and placeholders (the default, name:target[],
      # otherwise). The body's error leaves a placeholder and a warning,
      # as a built-in's does (MC-19). Any name is the caller's — sysml-*
      # included (MC-1) — except one the tool's macros already use
      # (MC-35, CLI-10), which is refused here.
      def inline(name, rx = nil, positional: [], written: nil, &body)
        if Builtin.include?(name.to_s)
          raise Error, "the macro name #{name} is this tool's; choose another name"
        end

        owner = self
        rx ||= Macros.optional_target_rx(name) # Asciidoctor's own forms take a target always or never
        grp = Class.new(Asciidoctor::Extensions::Group) do
          define_method(:activate) do |reg|
            Registry.register_inline(reg, owner.env, name, rx, positional, written, body)
          end
        end
        @ad_registry.groups[name.to_sym] = grp
        self
      end

      # block is inline's block-macro form: `name::[<target>][attrs]`,
      # with the same name rule (MC-35).
      def block(name, positional: [], written: nil, &body)
        if Builtin.include?(name.to_s)
          raise Error, "the macro name #{name} is this tool's; choose another name"
        end

        owner = self
        grp = Class.new(Asciidoctor::Extensions::Group) do
          define_method(:activate) do |reg|
            Registry.register_block(reg, owner.env, name, positional, written, body)
          end
        end
        @ad_registry.groups[name.to_sym] = grp
        self
      end

      # register_inline registers one inline macro (the built-ins and the
      # caller's own take the same path, MC-20). rx replaces the default
      # pattern (optional targets, quoted segments); positional names the
      # positional attributes; written is the macro as written for
      # warnings; body is the call's body, returning a String or an Inline
      # node.
      def self.register_inline(reg, env, name, rx, positional, written, body)
        klass = Class.new(InlineBase)
        klass.env = env
        klass.written = written
        klass.body = body
        config = {}
        config[:regexp] = rx if rx
        config[:pos_attrs] = positional unless positional.empty?
        reg.inline_macro klass, name.to_sym, config
      end

      # register_block registers one block macro.
      def self.register_block(reg, env, name, positional, written, body)
        klass = Class.new(BlockBase)
        klass.env = env
        klass.written = written
        klass.body = body
        config = {}
        config[:pos_attrs] = positional unless positional.empty?
        reg.block_macro klass, name.to_sym, config
      end

      # link is text, HTML already, linked to href, the page of element to:
      # an anchor node carrying AttrLink, converted by the document's
      # converter, so the output decides the markup (MC-18).
      def self.link(parent, to, href, text)
        a = Asciidoctor::Inline.new(parent, :anchor, text, type: :link, target: href,
                                                   attributes: { AttrLink => to })
        a.convert
      end

      # page_element is the element whose context a macro runs in (MC-2):
      # the nearest sysml-element attribute up the parent chain — a rep
      # item's, a sysml-doc's or a sysml-rep's block or inline node, when
      # the macro runs in model text (MC-10, MC-16, MC-27, MC-33) — else
      # the document attribute, the page's element. A missing attribute, or
      # one naming no element of the model, is the renderer's mistake: an
      # error.
      def self.page_element(parent, env)
        id = ""
        n = parent
        while n
          v = n.attr(AttrElement, nil, false)
          v = nil unless v.is_a?(String)
          break id = v if v && !v.empty?

          n = n.is_a?(Asciidoctor::AbstractNode) ? n.parent : nil
        end
        id = parent.document.attr(AttrElement) if id.empty?
        raise Error, "attribute #{AttrElement} is not set" if id.nil? || id.empty?

        element_of(env, id)
      end

      # page_of is the page's element (MC-2): the document's sysml-element
      # attribute, set when a page's representations are converted.
      # Wherever in model text a macro runs, its links lead from the
      # page's element (MC-18) and its warnings name the page (MC-7,
      # MC-19).
      def self.page_of(parent, env)
        id = parent.document.attr(AttrElement)
        raise Error, "attribute #{AttrElement} is not set" if id.nil? || id.empty?

        element_of(env, id)
      end

      # element_of is the element the attribute id names, its qualified
      # name read.
      def self.element_of(env, id)
        qn = env.m.qualified_name(id)
        Element.new(id:, qualified_name: qn)
      rescue Model::NoSuchElementError, Error => e
        raise Error, "attribute #{AttrElement} names #{id.inspect}: #{e.message}"
      end
    end

    # The processor classes the registration builds. Each carries the
    # rendering's env as a class variable of its own anonymous class, so
    # two renderings never share one.
    class InlineBase < Asciidoctor::Extensions::InlineMacroProcessor
      class << self
        attr_accessor :env, :written, :body
      end

      def process(parent, target, attrs)
        env = self.class.env
        # The context elements are read outside the rescue: a missing or
        # unknown sysml-element attribute is the renderer's mistake, and
        # a renderer bug stops the conversion (MC-19's exception).
        n = Registry.page_element(parent, env)
        p = Registry.page_of(parent, env)
        target = CGI.unescapeHTML(target)
        macro = self.class.written ? self.class.written.call(name, ":", target, attrs)
                                   : Macros.plain_written(name, ":", target, attrs)
        call = Call.new(parent, p, n, target, attrs, macro, env)
        out = self.class.body.call(call)
        # A String return goes out as an Inline node, not as the String
        # itself: Asciidoctor's substitution flags a custom inline macro
        # whose replacement is not an Inline with an INFO record per
        # occurrence ("expected substitution value ... of type Inline");
        # an unquoted quoted node's text is written verbatim.
        out.is_a?(String) ? Asciidoctor::Inline.new(parent, :quoted, out, type: :unquoted) : out.convert
      rescue StandardError => e
        env.fail(p, macro, e)
        # the placeholder too: as above, a String replacement is flagged
        Asciidoctor::Inline.new(parent, :quoted, Macros.placeholder_inline(parent, macro, e), type: :unquoted)
      end
    end

    class BlockBase < Asciidoctor::Extensions::BlockMacroProcessor
      class << self
        attr_accessor :env, :written, :body
      end

      def process(parent, target, attrs)
        env = self.class.env
        # Outside the rescue, as in InlineBase: renderer bugs stop the
        # conversion (MC-19's exception).
        n = Registry.page_element(parent, env)
        p = Registry.page_of(parent, env)
        macro = self.class.written ? self.class.written.call(name, "::", target, attrs)
                                   : Macros.plain_written(name, "::", target, attrs)
        call = Call.new(parent, p, n, target, attrs, macro, env)
        self.class.body.call(call)
      rescue StandardError => e
        env.fail(p, macro, e)
        create_pass_block(parent, Macros.placeholder_block(macro, e), nil)
      end
    end

    # Call is one use of a macro on the page of an element: what a macro's
    # body gets. page is the element whose page is being rendered (MC-2);
    # element is the element whose context the macro runs in (MC-2), the
    # no-target default and the base of relative names; target is the
    # target as written, unescaped; macro is the macro as written, for
    # warnings (sysml-value:mass[]).
    class Call
      attr_reader :parent, :page, :element, :target, :attrs, :macro
      attr_reader :e # the rendering's env, for macros that need it directly

      def initialize(parent, page, element, target, attrs, macro, env)
        @parent = parent
        @page = page
        @element = element
        @target = target
        @attrs = attrs
        @macro = macro
        @e = env
      end

      # model is the model, for the element facts (DS-4).
      def model
        @e.m
      end

      # warn reports a problem without failing (MC-19): a warning naming
      # the page and this macro, the message alone.
      def warn(message)
        @e.emit(Warning.of(@page.qualified_name, @macro, message))
      end

      # resolve finds the one element name refers to, seen from this
      # macro's context element, among the elements accept allows (MC-15).
      def resolve(name, accept: nil)
        @e.names.resolve(name, @element, accept)
      end

      # name_target is the element a target names (MC-15, MC-8): an
      # element, or metadata applied to an element and one of its
      # attributes, written [<element>::]@<metadata>[::<attribute>].
      def name_target
        Names.name_target(@target, @element, @e)
      end

      # link_to is the HTML text linked, on the page being rendered, to
      # the page of element id (MC-18).
      def link_to(id, text)
        @e.link_to(@parent, @page.id, id, text)
      end

      # evaluate evaluates the expression with the context element as its
      # subject (MC-14).
      def evaluate(expression)
        @e.m.evaluate(@element.qualified_name, expression)
      end
    end
  end
end
