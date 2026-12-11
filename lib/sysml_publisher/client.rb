# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# No require of the grpc gem here: the generated stubs below this module
# (sysml_publisher.rb requires them) are what carries it, and this file
# must load without native code for the Connect client's sake (DS-5) —
# its answer shapes are shared. The Sysml:: message classes are touched
# only inside the stub-calling methods, which the Connect client never
# enters.
require_relative "errors"

module SysmlPublisher
  # Client is the tool's client of a sysml-grpc service: the six RPCs the
  # tool needs of the forty the proto serves, shaped for the read layer
  # (Model). The generated stub (grpc/) stays generic; the tool-specific
  # semantics live here — the quirks of OpenSysML's wire (AGENTS.md §9):
  #
  # - ParseSources carries every document inline, named by its path, .kerml
  #   ones with LanguageKerML (inline content has no extension to infer
  #   from), so diagnostics name the model's files (DS-2).
  # - ElementProperties values are lists; Query keeps one value per
  #   property (§13, 1) — read multi-valued properties here, not by Query.
  # - Evaluate takes the subject by qualified name, element id or
  #   positional id (§13, 6), so a macro evaluates against the element,
  #   not its defaults.
  #
  # Not safe for concurrent use. Dial connects lazily: an unreachable
  # service shows on the first call, as Unavailable.
  class Client
    LanguageKerML = "kerml"

    attr_reader :stub

    def initialize(address)
      @stub = Sysml::SysMLService::Stub.new(address, :this_channel_is_insecure)
    end

    # deadline is the Time a call may run until. The grpc gem reads a
    # numeric deadline as an absolute epoch time, so seconds from now must
    # be converted here; every call takes seconds.
    def deadline(seconds)
      Time.now + seconds
    end

    def close; end # the grpc gem needs no explicit channel close here

    # ServerInfo answers what the service serves: its version and the named
    # capabilities, each an exact string a client can require.
    ServerInfo = Data.define(:version, :capabilities) do
      def has?(capability)
        capabilities.include?(capability)
      end
    end

    def server_info(seconds: 60)
      resp = @stub.get_server_info(Sysml::ServerInfoRequest.new, deadline: deadline(seconds))
      ServerInfo.new(version: resp.version, capabilities: resp.capabilities)
    end

    # Diagnostic is one parser diagnostic, as "file:line:col: severity:
    # message" — the shape every log record and error line carries.
    class Diagnostic
      attr_reader :severity, :message, :file, :line, :col

      def initialize(severity:, message:, span: nil)
        @severity = severity
        @message = message
        if span && !span.file.empty?
          @file = span.file
          @line = span.start_line
          @col = span.start_col
        end
      end

      def error?
        @severity == "error"
      end

      def to_s
        location = @file ? "#{@file}:#{@line}:#{@col}: " : ""
        "#{location}#{@severity}: #{@message}"
      end
    end

    # Parsed is a model the service parsed: its hash, which names every
    # later request, and the diagnostics of every document.
    Parsed = Data.define(:model_hash, :diagnostics)

    # parse_sources parses the documents as one model. Each document is
    # {path:, content:, language:} — inline content named by its path, so
    # diagnostics carry file:line (DS-2).
    def parse_sources(documents, seconds: 600)
      docs = documents.map do |d|
        Sysml::SourceDocument.new(content: d.fetch(:content), name: d.fetch(:path),
                                  language: d[:language] || "")
      end
      resp = @stub.parse_sources(Sysml::ParseSourcesRequest.new(documents: docs), deadline: deadline(seconds))
      unless resp.error.empty?
        raise Error, "the SysML service refused the model: #{resp.error}"
      end
      diags = resp.diagnostics.map { |d| Diagnostic.new(severity: d.severity, message: d.message, span: d.span) }
      Parsed.new(model_hash: resp.model_hash, diagnostics: diags)
    rescue GRPC::BadStatus => e
      raise GRPCError.new(e)
    end

    # QueryElement is one element a query selected, named by qualified or
    # positional name.
    QueryElement = Data.define(:id, :type, :properties)

    # QueryCondition is a query filter: one comparison, or several combined.
    # Build with Client.equals, .instance_of, .any, .all; a condition is
    # turned into the proto's Constraint on the call.
    class QueryCondition
      OPERATORS = {
        equal: :PRIMITIVE_OPERATOR_EQUAL,
        greater: :PRIMITIVE_OPERATOR_GREATER,
        less: :PRIMITIVE_OPERATOR_LESS,
        less_equal: :PRIMITIVE_OPERATOR_LESS_EQUAL,
        greater_equal: :PRIMITIVE_OPERATOR_GREATER_EQUAL,
        in: :PRIMITIVE_OPERATOR_IN,
        instance_of: :PRIMITIVE_OPERATOR_INSTANCE_OF
      }.freeze

      def self.primitive(property, operator, values)
        new(primitive: { inverse: false, property:, operator:, values: })
      end

      def self.composite(operator, operands)
        new(composite: { operator:, operands: })
      end

      def initialize(primitive: nil, composite: nil)
        @primitive = primitive
        @composite = composite
      end

      def to_proto
        if @composite
          Sysml::Constraint.new(
            composite: Sysml::CompositeConstraint.new(
              operator: @composite[:operator],
              constraint: @composite[:operands].map(&:to_proto)
            )
          )
        else
          Sysml::Constraint.new(
            primitive: Sysml::PrimitiveConstraint.new(
              inverse: @primitive[:inverse],
              property: @primitive[:property],
              operator: Sysml::PrimitiveOperator.resolve(@primitive[:operator]),
              value: @primitive[:values]
            )
          )
        end
      end

      # to_h is the constraint in the protojson form the Connect client
      # (DS-5) sends: the field names as the proto spells them, the enum
      # operators as their full names. The same condition feeds both
      # wires; the operator symbols are the enum names as written.
      def to_h
        if @composite
          { "composite" => { "operator" => @composite[:operator],
                             "constraint" => @composite[:operands].map(&:to_h) } }
        else
          { "primitive" => { "inverse" => @primitive[:inverse],
                             "property" => @primitive[:property],
                             "operator" => @primitive[:operator],
                             "value" => @primitive[:values] } }
        end
      end
    end

    # The query condition builders (the Go Equals/InstanceOf/All/Any).
    class << self
      def equals(property, *values)
        QueryCondition.primitive(property, :PRIMITIVE_OPERATOR_EQUAL, values)
      end

      def instance_of(*metaclasses)
        QueryCondition.primitive("@type", :PRIMITIVE_OPERATOR_INSTANCE_OF, metaclasses)
      end

      def all(*conditions)
        QueryCondition.composite(:COMPOSITE_OPERATOR_AND, conditions)
      end

      def any(*conditions)
        QueryCondition.composite(:COMPOSITE_OPERATOR_OR, conditions)
      end

      # Query selects elements of a model as the SysML v2 API & Services
      # Query resource does: scope, select, where, order_by.
      def query(select: [], where: nil, scope: [], order_by: [])
        { select:, where:, scope:, order_by: }
      end
    end

    def query(model_hash, query, seconds: 300)
      q = Sysml::Query.new(
        select: query[:select],
        where: query[:where]&.to_proto,
        scope: query[:scope],
        order_by: query[:order_by]
      )
      resp = @stub.query(Sysml::QueryRequest.new(model_hash:, query: q), deadline: deadline(seconds))
      resp.elements.map do |e|
        props = {}
        e.properties.each { |k, v| props[k] = v }
        QueryElement.new(id: e.id, type: e.type, properties: props)
      end
    rescue GRPC::BadStatus => e
      raise GRPCError.new(e)
    end

    # PropertyValue is one value of a metamodel property: an element
    # reference, or a scalar. text is the scalar as written.
    PropertyValue = Data.define(:element, :text, :bool) do
      def element?
        !element.nil?
      end
    end

    # ElementProperties is one element's read: its ref and the property
    # values read, by name, each a list. A property the metaclass does not
    # declare is absent, and is kept as absent by the cache, so it is not
    # asked again.
    ElementProperties = Data.define(:element, :values)

    # element_properties reads the named properties of the element id names:
    # an element form id (M__pd), a qualified name (M::pd) or a positional id
    # (M::@2). The answer carries one entry per requested name.
    def element_properties(model_hash, id, names, seconds: 120)
      resp = @stub.get_element_properties(
        Sysml::GetElementPropertiesRequest.new(model_hash:, element_id: id, properties: names),
        deadline: deadline(seconds)
      )
      unless resp.error.empty?
        # The model or the element was not found; the cache treats this as
        # no such element (ErrNoSuchElement's match).
        raise NoSuchElementError.new(id) if resp.error.include?("not found")

        raise Error, "reading #{id}: #{resp.error}"
      end
      values = {}
      resp.properties.each do |p|
        vals = p.values.map { |v| map_property_value(v) }
        values[p.name] = vals
      end
      ElementProperties.new(element: map_ref(resp.element), values:)
    rescue GRPC::BadStatus => e
      raise GRPCError.new(e)
    end

    # Value is one evaluated SysML value, the client's shape of the proto
    # oneof (the Go opensysml.Value analog). Numbers stay apart: Integer,
    # Rational, Float.
    module SysValue
      Null = Data.define(:reason) # the absence of a value, with the service's reason
      Unset = Class.new # a valueless feature of a value type
      Undetermined = Data.define(:reason) # the model leaves the answer open
      Infinity = Class.new # the unbounded value *
      InstanceID = Data.define(:id) # an object: composite, no single value
      Rational = Data.define(:numerator, :denominator)
      Quantity = Data.define(:magnitude, :unit)
      MeasurementRef = Data.define(:unit)
      EnumLiteral = Data.define(:name, :literal_id)
      Unknown = Data.define(:text)
    end

    # evaluate evaluates the expression with the element subject names as
    # its subject, so a feature reads that element's value. The subject may
    # be a qualified name, an element id or a positional id — the service
    # reads a name first, then an id (§13, 6).
    def evaluate(model_hash, expression, subject: nil, seconds: 120)
      resp = @stub.evaluate(
        Sysml::EvaluateRequest.new(model_hash:, expression:, subject_symbol_id: subject || ""),
        deadline: deadline(seconds)
      )
      unless resp.error.empty?
        raise Error, resp.error
      end
      map_value(resp.result)
    rescue GRPC::BadStatus => e
      raise GRPCError.new(e)
    end

    # RenderedView is a view the service rendered: its data (nodes, edges,
    # a table's columns and rows), and, with a form, the rendering written
    # in that form (dot, csv, text, ...).
    RenderedView = Data.define(:view, :kind, :columns, :rows, :text)

    # render_view renders the view named by qualified name; form asks for
    # the view also written in that form (needs render_view_form, which the
    # preflight requires).
    def render_view(model_hash, qualified_name, form: "", seconds: 120)
      resp = @stub.render_view(
        Sysml::RenderViewRequest.new(model_hash:, view: qualified_name, form:),
        deadline: deadline(seconds)
      )
      RenderedView.new(view: resp.view, kind: resp.kind, columns: resp.columns.to_a,
                       rows: resp.rows.map { |r| r.cells.to_a }, text: resp.text)
    rescue GRPC::BadStatus => e
      raise GRPCError.new(e)
    end


    def map_value(v)
      return nil if v.nil?

      case v.kind
      when :int_value then v.int_value
      when :real_value then v.real_value
      when :bool_value then v.bool_value
      when :string_value then v.string_value
      when :big_int_value then Integer(v.big_int_value, 10)
      when :rational_value then SysValue::Rational.new(v.rational_value.numerator.to_i, v.rational_value.denominator.to_i)
      when :instance_id then SysValue::InstanceID.new(v.instance_id)
      when :sequence then v.sequence.elements.map { |e| map_value(e) }
      when :null then SysValue::Null.new(v.null)
      when :unset then SysValue::Unset.new
      when :undetermined then SysValue::Undetermined.new(v.undetermined.reason)
      when :infinity then SysValue::Infinity.new
      when :quantity then SysValue::Quantity.new(magnitude: map_magnitude(v.quantity), unit: v.quantity.unit)
      when :measurement_ref then SysValue::MeasurementRef.new(v.measurement_ref.unit)
      when :enum_literal then SysValue::EnumLiteral.new(name: v.enum_literal.name, literal_id: v.enum_literal.literal_id)
      else SysValue::Unknown.new(v.kind.to_s)
      end
    end

    private

    def map_magnitude(q)
      case q.magnitude
      when :int_magnitude then q.int_magnitude
      when :real_magnitude then q.real_magnitude
      when :big_int_magnitude then Integer(q.big_int_magnitude, 10)
      when :rational_magnitude then SysValue::Rational.new(q.rational_magnitude.numerator.to_i, q.rational_magnitude.denominator.to_i)
      end
    end

    def map_ref(r)
      return nil if r.nil?

      Ref.new(id: r.id, qualified_name: r.qualified_name, metaclass: r.metaclass)
    end

    def map_property_value(v)
      case v.value
      when :element then PropertyValue.new(element: map_ref(v.element), text: nil, bool: nil)
      when :string_value then PropertyValue.new(element: nil, text: v.string_value, bool: nil)
      when :bool_value then PropertyValue.new(element: nil, text: v.bool_value.to_s, bool: v.bool_value)
      when :int_value then PropertyValue.new(element: nil, text: v.int_value.to_s, bool: nil)
      when :real_value then PropertyValue.new(element: nil, text: format_real(v.real_value), bool: nil)
      when :number then PropertyValue.new(element: nil, text: v.number, bool: nil)
      end
    end

    def format_real(f)
      format("%.17g", f).sub(/\.0\z/, "")
    end

    # CallError is a refused call: the transport's status as the tool
    # reports it — the gRPC status (GRPCError) or the Connect wire's error
    # code (ConnectClient). The read layer rescues CallError, so a client
    # of either wire reports a refusal alike; details is the status's own
    # message, without the code suffix.
    class CallError < Error
      attr_reader :code

      def details = @details

      def initialize(details, code)
        @details = details.to_s
        @code = code
        super("#{@details} (#{code})")
      end
    end

    # GRPCError is a refused call over gRPC: the gRPC status as the tool
    # reports it.
    class GRPCError < CallError
      attr_reader :status

      def initialize(status)
        @status = status
        super(status.details || status.message, status.class.name.split("::").last)
      end
    end

    # NoSuchElementError matches the error Model::Props raises for an id the
    # model does not know (the Go ErrNoSuchElement).
    class NoSuchElementError < Error
      attr_reader :id

      def initialize(id)
        @id = id
        super("model: no such element: #{id}")
      end
    end
  end
end
