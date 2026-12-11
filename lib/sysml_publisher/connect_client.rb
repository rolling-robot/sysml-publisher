# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

require "json"

# The gem's umbrella (require "connectrpc") loads its whole surface, the
# server side included — and server code needs socket, which WASM Ruby
# has none of. The client needs only these; the list is the client's
# require chain, everything the umbrella loads minus everything
# server-side. None of them touches socket or net/http: the Net::HTTP
# transport is required lazily by the gem's Client only when no custom
# transport is given, and ConnectTransport always gives one on WASM
# (DS-5's transport seam).
%w[
  connectrpc/version
  connectrpc/method
  connectrpc/streaming/method
  connectrpc/metadata
  connectrpc/error
  connectrpc/cancellation
  connectrpc/deadline
  connectrpc/keepalive
  connectrpc/protocol
  connectrpc/compression
  connectrpc/instrumentation
  connectrpc/get_query
  connectrpc/grpc
  connectrpc/interceptors
  connectrpc/client
].each { |file| require file }

# The answer shapes (and CallError) are Client's; client.rb loads
# without the grpc gem now — its stub calls are all inside methods.
require_relative "client"
# The transport the calls ride, picked by the platform.
require_relative "connect_transport"

module SysmlPublisher
  # ConnectClient is the tool's client of a sysml-grpc service over the
  # service's Connect surface: the same six RPCs with Client's interface
  # and answers, carried by plain HTTP + JSON — no grpc gem, no
  # google-protobuf, no native code (DS-5). The service serves Connect on
  # the same port as gRPC (AGENTS.md §2), so one address serves both.
  #
  # Messages cross as plain Ruby hashes: a hash binding generates the
  # protojson form (field names lowerCamelCase, enum values their full
  # names, zero values omitted), and the answer's JSON is normalized to
  # the shapes Client returns, so the read layer above cannot tell which
  # client it reads through. The wire rules the December probe pinned
  # (21/22 answers byte-identical against the gRPC client, PLAN.md):
  # int64 fields arrive as JSON strings; unset/empty fields are omitted —
  # normalize with .to_s; maps arrive as objects.
  #
  # A transport-level refusal (the HTTP status the Connect protocol
  # carries its errors in) arrives as ConnectRPC::Error and is raised as
  # Client::CallError; an in-message error field is the service's own
  # refusal, checked by the same rules Client checks (NoSuchElementError
  # for "not found" in element_properties, Error otherwise).
  #
  # Not safe for concurrent use, like Client. Dial connects lazily: an
  # unreachable service shows on the first call.
  class ConnectClient
    LanguageKerML = "kerml"

    # The answer shapes are Client's — one definition of each. Error is
    # SysmlPublisher::Error, the read layer's error class, resolved the
    # way Client itself resolves it.
    ServerInfo = Client::ServerInfo
    Diagnostic = Client::Diagnostic
    Parsed = Client::Parsed
    QueryElement = Client::QueryElement
    PropertyValue = Client::PropertyValue
    ElementProperties = Client::ElementProperties
    RenderedView = Client::RenderedView
    NoSuchElementError = Client::NoSuchElementError

    # Span is a diagnostic's source location in the shape
    # Client::Diagnostic reads it: file, start_line, start_col.
    Span = Data.define(:file, :start_line, :start_col)

    # HashBinding treats messages as plain Ruby hashes: encode generates
    # the protojson form, decode parses JSON. The types are symbols the
    # Method carries for the seam's sake — no descriptors exist, the
    # hashes are the schema. A malformed answer is a CodecError, which
    # the gem's client turns into a CallError.
    class HashBinding
      def encode(message, type:, codec:)
        JSON.generate(message)
      end

      def decode(bytes, type:, codec:)
        JSON.parse(bytes)
      rescue JSON::ParserError => e
        raise ConnectRPC::CodecError, e.message
      end
    end

    def self.rpc(name, request_type, response_type)
      ConnectRPC::Method.new(service: "sysml.SysMLService", name: name,
                             request_type:, response_type:)
    end
    private_class_method :rpc

    METHOD = {
      server_info: rpc("GetServerInfo", :server_info_request, :server_info_response),
      parse_sources: rpc("ParseSources", :parse_sources_request, :parse_sources_response),
      query: rpc("Query", :query_request, :query_response),
      element_properties: rpc("GetElementProperties", :get_element_properties_request, :get_element_properties_response),
      evaluate: rpc("Evaluate", :evaluate_request, :evaluate_response),
      render_view: rpc("RenderView", :render_view_request, :render_view_response)
    }.freeze

    # address is the service's address, a bare host:port (HTTP, the way
    # ModelFolder passes one) or a full http(s) URL. transport is the
    # HTTP transport the calls ride: the platform's default when not
    # given — Net::HTTP over CRuby, the fetch transport (WASM) where
    # Net::HTTP cannot exist (no sockets). The rest of the client is
    # pure Ruby, the same code on both (DS-5).
    def initialize(address, transport: nil)
      base = address.start_with?("http://", "https://") ? address : "http://#{address}"
      @client = ConnectRPC::Client.new(base_url: base, codec: :json,
                                       binding: HashBinding.new,
                                       transport: transport || ConnectTransport.default)
    end

    def close; end # no channel to release: every call is one HTTP request

    def server_info(seconds: 60)
      si = call(:server_info, {}, seconds)
      ServerInfo.new(version: si["version"].to_s, capabilities: si["capabilities"] || [])
    end

    def parse_sources(documents, seconds: 600)
      docs = documents.map do |d|
        { "content" => d.fetch(:content), "name" => d.fetch(:path),
          "language" => d[:language] || "" }
      end
      resp = call(:parse_sources, { "documents" => docs }, seconds)
      unless resp["error"].to_s.empty?
        raise Error, "the SysML service refused the model: #{resp['error']}"
      end
      diags = (resp["diagnostics"] || []).map do |d|
        Diagnostic.new(severity: d["severity"], message: d["message"], span: span(d["span"]))
      end
      Parsed.new(model_hash: resp["modelHash"].to_s, diagnostics: diags)
    end

    def query(model_hash, q, seconds: 300)
      request = { "modelHash" => model_hash,
                  "query" => { "scope" => q[:scope], "select" => q[:select],
                               "orderBy" => q[:order_by] } }
      request["query"]["where"] = q[:where].to_h if q[:where]
      resp = call(:query, request, seconds)
      (resp["elements"] || []).map do |e|
        props = (e["properties"] || {}).each_with_object({}) { |(k, v), acc| acc[k] = v }
        QueryElement.new(id: e["id"].to_s, type: e["type"].to_s, properties: props)
      end
    end

    def element_properties(model_hash, id, names, seconds: 120)
      resp = call(:element_properties,
                  { "modelHash" => model_hash, "elementId" => id, "properties" => names },
                  seconds)
      unless resp["error"].to_s.empty?
        # The model or the element was not found; the cache treats this as
        # no such element (ErrNoSuchElement's match), as Client does.
        raise NoSuchElementError.new(id) if resp["error"].include?("not found")

        raise Error, "reading #{id}: #{resp['error']}"
      end
      values = {}
      (resp["properties"] || []).each do |p|
        values[p["name"]] = (p["values"] || []).map { |v| property_value(v) }
      end
      ElementProperties.new(element: ref(resp["element"]), values:)
    end

    def evaluate(model_hash, expression, subject: nil, seconds: 120)
      request = { "modelHash" => model_hash, "expression" => expression }
      request["subjectSymbolId"] = subject unless subject.nil? || subject.empty?
      resp = call(:evaluate, request, seconds)
      raise Error, resp["error"] unless resp["error"].to_s.empty?

      map_value(resp["result"])
    end

    def render_view(model_hash, qualified_name, form: "", seconds: 120)
      request = { "modelHash" => model_hash, "view" => qualified_name }
      request["form"] = form unless form.empty?
      resp = call(:render_view, request, seconds)
      RenderedView.new(view: resp["view"].to_s, kind: resp["kind"].to_s,
                       columns: resp["columns"] || [],
                       rows: (resp["rows"] || []).map { |r| r["cells"] || [] },
                       text: resp["text"].to_s)
    end

    # map_value is the Value oneof in its protojson spelling, to the
    # SysValue shapes Client's map_value answers. Numbers stay apart:
    # Integer, Rational, Float.
    def map_value(v)
      return nil if v.nil?
      return Client::SysValue::InstanceID.new(Integer(v["instanceId"], 10)) if v.key?("instanceId")
      return Client::SysValue::Rational.new(
        Integer(v["rationalValue"]["numerator"], 10), Integer(v["rationalValue"]["denominator"], 10)
      ) if v.key?("rationalValue")

      case
      when v.key?("intValue") then Integer(v["intValue"], 10)
      when v.key?("realValue") then v["realValue"]
      when v.key?("boolValue") then v["boolValue"]
      when v.key?("stringValue") then v["stringValue"]
      when v.key?("bigIntValue") then Integer(v["bigIntValue"], 10)
      when v.key?("sequence") then v["sequence"]["elements"].map { |e| map_value(e) }
      when v.key?("null") then Client::SysValue::Null.new(v["null"])
      when v.key?("unset") then Client::SysValue::Unset.new
      when v.key?("undetermined")
        Client::SysValue::Undetermined.new(v["undetermined"]["reason"].to_s)
      when v.key?("infinity") then Client::SysValue::Infinity.new
      when v.key?("quantity")
        q = v["quantity"]
        Client::SysValue::Quantity.new(magnitude: map_magnitude(q), unit: q["unit"].to_s)
      when v.key?("measurementRef")
        Client::SysValue::MeasurementRef.new(v["measurementRef"]["unit"].to_s)
      when v.key?("enumLiteral")
        Client::SysValue::EnumLiteral.new(name: v["enumLiteral"]["name"],
                                          literal_id: v["enumLiteral"]["literalId"])
      else Client::SysValue::Unknown.new(v.keys.join(","))
      end
    end

    private

    def call(name, request, seconds)
      @client.call(METHOD.fetch(name), request, timeout: seconds).message
    rescue ConnectRPC::Error => e
      raise Client::CallError.new(e.message, code_name(e.code))
    end

    # code_name is the Connect code as CallError reports one, gRPC's
    # status-class spelling: "not_found" as "NotFound".
    def code_name(code)
      code.split("_").map(&:capitalize).join
    end

    def map_magnitude(q)
      if q.key?("intMagnitude") then Integer(q["intMagnitude"], 10)
      elsif q.key?("realMagnitude") then q["realMagnitude"]
      elsif q.key?("bigIntMagnitude") then Integer(q["bigIntMagnitude"], 10)
      elsif q.key?("rationalMagnitude")
        Client::SysValue::Rational.new(Integer(q["rationalMagnitude"]["numerator"], 10),
                                       Integer(q["rationalMagnitude"]["denominator"], 10))
      end
    end

    def ref(r)
      return nil if r.nil?

      Ref.new(id: r["id"].to_s, qualified_name: r["qualifiedName"].to_s,
              metaclass: r["metaclass"].to_s)
    end

    # span is the answer's location in the shape Client::Diagnostic reads
    # it; a span with no file is no location at all.
    def span(s)
      return nil if s.nil? || s["file"].to_s.empty?

      Span.new(file: s["file"], start_line: s["startLine"], start_col: s["startCol"])
    end

    def property_value(v)
      case
      when v.key?("element") then PropertyValue.new(element: ref(v["element"]), text: nil, bool: nil)
      when v.key?("stringValue") then PropertyValue.new(element: nil, text: v["stringValue"], bool: nil)
      when v.key?("boolValue") then PropertyValue.new(element: nil, text: v["boolValue"].to_s, bool: v["boolValue"])
      when v.key?("intValue") then PropertyValue.new(element: nil, text: v["intValue"].to_s, bool: nil)
      when v.key?("realValue")
        PropertyValue.new(element: nil, text: format("%.17g", v["realValue"]).sub(/\.0\z/, ""), bool: nil)
      when v.key?("number") then PropertyValue.new(element: nil, text: v["number"], bool: nil)
      end
    end
  end
end
