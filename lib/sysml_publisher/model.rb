# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

module SysmlPublisher
  # Ref identifies an element: one of the model, or a standard-library
  # element the model refers to.
  class Ref < Data.define(:id, :qualified_name, :metaclass)
    NO_REF = new(id: "", qualified_name: "", metaclass: "")

    def self.of(ref)
      ref || NO_REF
    end

    # name is the last segment of the qualified name, unquoted: Real for
    # ScalarValues::Real, top speed for M::'top speed'; "" for an unnamed
    # element.
    def name
      qn = qualified_name
      if (i = self.class.last_separator(qn)) >= 0
        qn = qn[(i + 2)..]
      end
      if qn.length >= 2 && qn.start_with?("'") && qn.end_with?("'")
        qn = qn[1..-2].gsub("\\'", "'").gsub("\\\\", "\\")
      end
      qn
    end

    # last_separator is the index of the last "::" outside quotes, -1 if
    # none.
    def self.last_separator(qn)
      last = -1
      quoted = false
      i = 0
      while i < qn.length
        c = qn[i]
        if c == "\\" && quoted
          i += 1
        elsif c == "'"
          quoted = !quoted
        elsif !quoted && qn[i, 2] == "::"
          last = i
          i += 1
        end
        i += 1
      end
      last
    end
  end

  # Model reads one parsed model the way the SysML v2 API serves it (DS-4):
  # element queries (query), reads of one element's metamodel properties
  # (props, cached), facts built on them (names, docs, representations,
  # specializations, metadata bindings) and expression evaluation
  # (evaluate). Nothing exports the whole model. The service parses and
  # holds it (DS-1); what this side keeps is the files' paths, the
  # diagnostics, and the read caches. Not safe for concurrent use.
  class Model
    # UnnamedName stands in for the name of an element without one, wherever
    # this tool shows its name (PG-5).
    UnnamedName = "Unnamed"

    attr_reader :element_count, :tops
    # Tops are the top-level elements, in file order: the members of each
    # file's root namespace.

    def initialize(client, parsed, logger: nil)
      @client = client
      @parsed = parsed
      @logger = logger
      @slow_ms = SlowMs
      @element_count = 0
      @tops = []
      @cache = {} # element id (and every name it was asked by) => cache entry
      @own = {}   # the ids of the model's own elements, from read_index
      @stats = Stats.zero
    end

    # SlowMs is when a read stops being cheap: any model read, evaluation
    # or query over it is a DEBUG record (CLI-6), so a run slowed by the
    # service can be attributed to the element it was about. slow_ms is
    # the threshold in use, lowered by tests.
    SlowMs = 100

    attr_accessor :logger, :slow_ms

    # Stats count how the model was read: the cost of reading it through
    # queries and element reads rather than one export (DS-4). Mutable
    # counts; answer dup for reporting.
    class Stats < Struct.new(:queries, :reads, :hits, keyword_init: true)
      def self.zero
        new(queries: 0, reads: 0, hits: 0)
      end
    end

    def stats
      @stats.dup
    end

    # close releases the client. What was read stays cached, but nothing
    # more can be read; the service keeps running.
    def close
      @client.close
    end

    def contains?(id)
      @own.key?(id)
    end

    # read_index queries every element once: the count, the ids of the
    # model's own elements, and those without an owner, which are the
    # top-level ones, in file order. The query names elements by qualified
    # or positional name, so each is read once (its name, a cheap property)
    # for its id.
    def read_index
      all = query(Client.query(select: ["owner"]))
      @element_count = all.length
      all.each do |e|
        p = props(e.id, "name")
        @own[p.element.id] = true
        @tops << p.element if e.properties["owner"].nil? || e.properties["owner"] == ""
      end
    end

    # evaluate evaluates a SysML expression with the element subject as its
    # subject, so a feature reads that element's value: its own, a
    # redefinition's, or one inherited from its types.
    def evaluate(subject, expression)
      raise Error, "the model is closed" unless @client

      from = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      r = @client.evaluate(@parsed.model_hash, expression, subject:)
      slow("slow evaluate", from, element: subject, expression: expression)
      r
    end

    # render_view renders the view with that qualified name as the view's
    # data; with form it also writes the view in that form (MC-21).
    def render_view(qualified_name, form: "")
      raise Error, "the model is closed" unless @client

      @client.render_view(@parsed.model_hash, qualified_name, form:)
    end

    # query selects the model's elements a query matches, in declaration
    # order. A property it selects gives one value per element (AGENTS.md
    # §13): read multi-valued properties with props.
    def query(q)
      raise Error, "the model is closed" unless @client

      @stats.queries += 1
      begin
        from = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        r = @client.query(@parsed.model_hash, q)
        slow("slow query", from)
      rescue Client::GRPCError => e
        raise Error, "querying the model: #{e.message}"
      end
      r
    end

    # slow logs the DEBUG record when a call took SlowMs or longer, as
    # "duration" and whatever the caller knew about what it was for
    # (CLI-6). No logger, no record: the model without one is silent, as
    # the macros' read layer always was.
    private def slow(msg, from, **kw)
      ms = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - from) * 1000
      return if ms < @slow_ms

      @logger&.debug(msg, **{ duration: "#{ms.round(2)}ms" }.merge(kw))
    end

    # Props are metamodel properties of one element, as props read them.
    class Props
      attr_reader :element

      def initialize(element, values)
        @element = element
        @values = values
      end

      # refs are the elements a property refers to, in order; none when the
      # property is empty, absent, or holds no elements.
      def refs(name)
        (@values[name] || []).select(&:element?).map { |v| v.element }
      end

      # ref is the first element a property refers to, the zero Ref when
      # none.
      def ref(name)
        r = refs(name).first
        Ref.of(r)
      end

      # str is the first value of a property as text ("" when it has none):
      # a string as it is, a number or boolean as written.
      def str(name)
        v = (@values[name] || []).find { |x| !x.element? }
        v ? v.text : ""
      end

      # bool is a boolean property; false when absent.
      def bool(name)
        v = (@values[name] || []).find { |x| !x.bool.nil? }
        v ? v.bool : false
      end
    end

    # props reads the named properties of the element id names: an element
    # form id (M__pd), a qualified name (M::pd) or a positional id (M::@2).
    # Values are cached, so asking again costs nothing. A property the
    # element's metaclass does not declare reads as empty. The cache entry
    # is shared by every name the element was asked by: its form id is the
    # key, and each name asked by points at the same entry.
    def props(id, *names)
      raise Error, "the model is closed" unless @client

      entry = @cache[id]
      missing = nil
      if entry.nil?
        missing = names
      else
        missing = names.reject { |n| entry[:values].key?(n) }
        @stats.hits += 1 if missing.empty?
      end
      if entry.nil? || !missing.empty?
        @stats.reads += 1
        begin
          from = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          ep = @client.element_properties(@parsed.model_hash, id, missing)
          slow("slow read", from, element: ep.element.qualified_name,
               properties: missing.join(","))
        rescue Client::NoSuchElementError
          raise NoSuchElementError, id
        rescue Client::GRPCError => e
          raise Error, "reading #{id}: #{e.message}"
        end
        ref = ep.element
        raise NoSuchElementError, id if ref.id.empty?

        entry = @cache[ref.id]
        if entry.nil?
          entry = { ref: ref, values: {} }
          @cache[ref.id] = entry
        end
        @cache[id] = entry
        ep.values.each { |name, vals| entry[:values][name] = vals }
        missing.each { |n| entry[:values][n] ||= [] }
      end
      Props.new(entry[:ref], entry[:values])
    end

    # --- the element facts (they work for any element, page or not) ---

    # name is the element's name: its declared name, or the one it gets
    # otherwise (a redefining feature borrows the redefined feature's); ""
    # when it has none. A library element's is the last segment of its
    # qualified name.
    def name(id)
      p = props(id, "name")
      n = p.str("name")
      return n unless n.empty?

      p.element.name
    end

    # short_name is the element's short name, "" when it has none.
    def short_name(id)
      props(id, "shortName").str("shortName")
    end

    # qualified_name is how the element is identified in messages and to
    # the evaluator: its qualified name, or for an element without one its
    # positional name, its owner's name followed by @ and its position
    # among the owner's members (M::@2, counted from 0), as OpenSysML
    # writes it. A root namespace, which is no element of the model's
    # text, has "".
    def qualified_name(id)
      p = props(id, "owner")
      return p.element.qualified_name unless p.element.qualified_name.empty?

      owner = p.ref("owner")
      return "" if owner.id.empty?

      members = members(owner.id)
      i = members.index { |r| r.id == p.element.id }
      raise Error, "#{p.element.id} is not among the members of its owner #{owner.id}" if i.nil?

      prefix = qualified_name(owner.id)
      if prefix.empty?
        "@#{i}"
      else
        "#{prefix}::@#{i}"
      end
    end

    # owner is the element that owns the element; the zero Ref for a root
    # namespace.
    def owner(id)
      props(id, "owner").ref("owner")
    end

    # members are the element's owned members, in declaration order.
    def members(id)
      props(id, "ownedMember").refs("ownedMember")
    end

    # types are the element's types, in declaration order, those a usage
    # gets through what it subsets or redefines included; none for an
    # element that is not a feature.
    def types(id)
      props(id, "type").refs("type")
    end

    # docs are the bodies of the element's doc comments, trimmed, in
    # declaration order.
    def docs(id)
      props(id, "documentation").refs("documentation").map do |d|
        props(d.id, "body").str("body").strip
      end
    end

    # Representation is a textual representation, in any language.
    Representation = Data.define(:id, :owner, :language, :body)

    # representation reads the textual representation id names.
    def representation(id)
      p = props(id, "owner", "language", "body")
      Representation.new(id: p.element.id, owner: p.ref("owner").id,
                         language: p.str("language"), body: p.str("body"))
    end

    # representations are the textual representations the element owns, in
    # any language, in declaration order.
    def representations(id)
      props(id, "textualRepresentation").refs("textualRepresentation").map do |r|
        representation(r.id)
      end
    end

    # generals are the ids of the elements the element specializes
    # directly, through any specialization it owns (typing,
    # subclassification, subsetting, redefinition, reference subsetting)
    # and, for a usage, the specializations its semantic metadata's base
    # type implies (SysML v2 §7.27): the API's derived `type` answer
    # carries those, since the implied specialization relationship itself
    # exports nowhere (AGENTS.md §13), so #adoc's base reaches the tree's
    # inheritance walk. In declaration order, owned specializations first,
    # each once. A standard-library element's are not read, and are none:
    # reading any library element makes OpenSysML build its library
    # document's element form, seconds per document (AGENTS.md §13, 13),
    # and the library has no pages.
    def generals(id)
      return [] unless contains?(id)

      p = props(id, "ownedSpecialization", "type")
      out = []
      seen = {}
      add = lambda do |g|
        if !g.empty? && g != p.element.id && !seen[g]
          seen[g] = true
          out << g
        end
      end
      p.refs("ownedSpecialization").each do |s|
        begin
          sp = props(s.id, "general")
        rescue NoSuchElementError
          # A standard-library element can list relationships that cannot
          # be read (AGENTS.md §13, 12); the library has no pages.
          next
        end
        add.call(sp.ref("general").id)
      end
      p.refs("type").each { |t| add.call(t.id) }
      out
    end

    # redefined are the ids of the features the feature redefines, in
    # declaration order.
    def redefined(id)
      props(id, "ownedRedefinition").refs("ownedRedefinition").filter_map do |r|
        begin
          rp = props(r.id, "redefinedFeature")
        rescue NoSuchElementError
          next nil # as in generals
        end
        f = rp.ref("redefinedFeature").id
        f.empty? ? nil : f
      end
    end

    # specializes reports whether element specific is typed by,
    # subclasses or subsets element general, directly or through a chain of
    # such relationships (part spare : Sport with Sport :> Wheel
    # specializes Wheel). No element specializes itself.
    def specializes?(specific, general)
      return false if specific == general

      seen = { specific => true }
      queue = generals(specific)
      until queue.empty?
        g = queue.shift
        return true if g == general

        next if seen[g]

        seen[g] = true
        queue.concat(generals(g))
      end
      false
    end

    # --- metadata (what an element's own usage of a metadata def binds) ---

    # Binding is one value a metadata usage binds to an attribute of its
    # def. text is the value: a string literal's text, or another literal
    # as it is written ("7", "true"); "" for an expression the API does not
    # give a value for. string? reports a string literal.
    Binding = Data.define(:text, :is_string) do
      def string?
        is_string
      end
    end

    # metadata returns what the element's own usage of the metadata def
    # named def_name binds, by attribute name. ok is false when the element
    # owns no such usage.
    #
    # Annotations the element inherits are not included: an inherited
    # annotation is resolved per element over generals. OpenSysML's
    # inherited_feature leaves metadata usages out where they are owned
    # through an OwningMembership, and inherited_membership has no
    # nearest-first order (AGENTS.md §13).
    def metadata(id, def_name)
      members(id).each do |r|
        next unless r.metaclass == "MetadataUsage"

        p = props(r.id, "metadataDefinition")
        next unless p.ref("metadataDefinition").name == def_name

        values = metadata_values(r.id)
        return [values, true]
      end
      [nil, false]
    end

    # metadata_values are the attribute values a metadata usage binds, by
    # attribute name: each member that redefines an attribute of the def,
    # the first binding of a name winning.
    def metadata_values(usage)
      values = {}
      members(usage).each do |a|
        next unless %w[AttributeUsage ReferenceUsage].include?(a.metaclass)

        name = name(a.id)
        next if name.empty?
        next if values.key?(name)

        expr = value_of(a.id)
        next if expr.empty?

        vp = props(expr, "value")
        values[name] = Binding.new(text: vp.str("value"), is_string: vp.element.metaclass == "LiteralString")
      end
      values
    end

    # value_of is the id of the feature's value expression: its owned
    # member of a literal or expression metaclass (AGENTS.md §13, 18), ""
    # when it has none.
    def value_of(feature)
      members(feature).each do |r|
        return r.id if r.metaclass.start_with?("Literal") || r.metaclass.end_with?("Expression")
      end
      ""
    end

    # ErrNoSuchElement's message is the one props raises for an id the
    # model does not know.
    class NoSuchElementError < Error
      attr_reader :id

      def initialize(id)
        @id = id
        super("model: no such element: #{id}")
      end
    end
  end
end
