# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# The Connect client (DS-5): the same reads the gRPC client makes, over
# the service's Connect surface (plain HTTP + JSON, no native gems),
# answered in the same shapes — the two clients compared answer for
# answer over one fixture, so the read layer above cannot tell which one
# it reads through; a transport-level refusal is Client::CallError.
require_relative "test_helper"

module SysmlPublisher
  class ConnectClientTest < Minitest::Test
    FIXTURE = File.join(FIXTURES, "value-table")
    VIEWS = File.join(FIXTURES, "views")

    def setup
      @api = Servicetest.api
      @grpc = Client.new(@api)
      @connect = ConnectClient.new(@api)
      @grpc_parsed = @grpc.parse_sources(documents)
      @connect_parsed = @connect.parse_sources(documents)
    end

    def teardown
      @grpc.close
      @connect.close
    end

    def documents
      [FIXTURE, VIEWS].flat_map do |dir|
        ModelFolder.model_files(dir).map do |path|
          { path:, content: File.read(path),
            language: path.end_with?(".kerml") ? Client::LanguageKerML : "" }
        end
      end
    end

    def grpc_hash = @grpc_parsed.model_hash
    def connect_hash = @connect_parsed.model_hash

    # DS-5: the preflight facts agree — the same version, the same
    # capabilities, every one the tool requires among them (ER-1's list).
    def test_server_info_answers_the_same_capabilities
      a = @grpc.server_info
      b = @connect.server_info
      assert_equal a.version, b.version
      assert_equal a.capabilities, b.capabilities
      ModelFolder::RequiredCapabilities.each { |c| assert b.has?(c) }
    end

    # DS-5: a parse answers the same model hash and the same diagnostics,
    # each diagnostic the same severity, message and location.
    def test_parse_sources_answers_the_same_model
      assert_equal @grpc_parsed.model_hash, @connect_parsed.model_hash
      assert_equal @grpc_parsed.diagnostics, @connect_parsed.diagnostics
    end

    # DS-5: a query answers the same elements, all of them and filtered,
    # each with the same properties; and a positional id read (§13, 6)
    # answers the same values.
    def test_query_answers_the_same_elements
      all_grpc = @grpc.query(grpc_hash, Client.query)
      all_connect = @connect.query(connect_hash, Client.query)
      assert_equal all_grpc, all_connect

      where = Client.instance_of("PartDefinition")
      selected = Client.query(select: ["@type", "documentation"], where:)
      assert_equal @grpc.query(grpc_hash, selected), @connect.query(connect_hash, selected)

      # A positional id from the answer reads identically.
      positional = all_connect.map(&:id).find { |id| id.include?("@") }
      assert positional, "the fixture has an implicit member to read"
      assert_equal @grpc.element_properties(grpc_hash, positional, %w[name type owner]),
                   @connect.element_properties(connect_hash, positional, %w[name type owner])
    end

    # DS-5: an element read answers the same reference and the same
    # values, each value the same shape (element ref, string, bool, int,
    # real); a missing element is NoSuchElementError by both wires.
    def test_element_properties_answers_the_same_values
      cases = [
        ["VT::Pump", %w[name documentation ownedMember]],
        ["VT::Pump", %w[owner type]],
        ["VT::Base", %w[name]]
      ]
      cases.each do |id, names|
        assert_equal @grpc.element_properties(grpc_hash, id, names),
                     @connect.element_properties(connect_hash, id, names), id
      end
      err = assert_raises(Client::NoSuchElementError) do
        @connect.element_properties(connect_hash, "VT::nothing", %w[name])
      end
      assert_equal "VT::nothing", err.id
    end

    # DS-5: an evaluation answers the same value in the same shape —
    # integer, rational, quantity with its unit, string, bool, an
    # enumeration literal, a composite value as an instance id — and a
    # failed evaluation raises the same error on both wires (the
    # message is the service's own; the parity, not the wording, is
    # pinned here).
    def test_evaluate_answers_the_same_values
      evals = [
        ["2 + 2", nil],
        ["1 / 3", nil],
        ["10 [km/h] * 2", "VT::Pump"],
        ["true", nil],
        ["\"txt\"", nil],
        ["self.mass", "VT::Pump"],
        ["self.level", "VT::Pump"],
        ["self.size", "VT::Pump"],
        ["self.label", "VT::Pump"],
        ["bogus +", nil]
      ]
      evals.each do |expression, subject|
        if expression == "bogus +"
          assert_raises(Error) { @connect.evaluate(connect_hash, expression) }
          assert_raises(Error) { @grpc.evaluate(grpc_hash, expression) }
        else
          a = @grpc.evaluate(grpc_hash, expression, subject:)
          b = @connect.evaluate(connect_hash, expression, subject:)
          assert_equal a, b, "#{expression} (#{subject.inspect})"
          # One value of each kind, seen on the Connect wire (the gRPC
          # answer is asserted equal above): a quantity, a rational, an
          # enum literal, a composite instance id.
          case expression
          when "self.mass"
            assert_kind_of Client::SysValue::Quantity, b
            assert_equal 7.5, b.magnitude
            assert_equal "kg", b.unit
          when "1 / 3"
            assert_equal Client::SysValue::Rational.new(1, 3), b
          when "10 [km/h] * 2"
            assert_kind_of Client::SysValue::Quantity, b
            assert_equal Client::SysValue::Rational.new(50, 9), b.magnitude
          when "self.level"
            assert_equal "Level::low", b.name
          when "self.size"
            assert_kind_of Client::SysValue::InstanceID, b
          end
        end
      end
    end

    # DS-5: a rendered view answers the same data — view, kind, columns,
    # rows — and, with a form, the same text (a diagram's dot, a table's
    # csv); the data form of a table refuses the dot form with the same
    # error.
    def test_render_view_answers_the_same_data
      [["V::sys::interfaces", ""], ["V::partsTable", ""], ["V::partsTable", "csv"]].each do |view, form|
        a = @grpc.render_view(grpc_hash, view, form:)
        b = @connect.render_view(connect_hash, view, form:)
        assert_equal a, b, "#{view} (#{form.empty? ? "data" : form})"
      end
      assert_equal @grpc.render_view(grpc_hash, "V::sys::interfaces", form: "dot").text,
                   @connect.render_view(connect_hash, "V::sys::interfaces", form: "dot").text
    end

    # DS-5: a service that answers nothing is a CallError, gRPC's status
    # spelling ("Unavailable"), the way the read layer's rescue expects.
    def test_an_unreachable_service_is_a_call_error
      dead = ConnectClient.new("127.0.0.1:59999")
      err = assert_raises(Client::CallError) { dead.server_info(seconds: 5) }
      assert_equal "Unavailable", err.code
      assert err.message.end_with?("(Unavailable)"), err.message
    end

    # DS-5: the read layer reads through the Connect client unmodified —
    # a model loaded through it builds the same tree and answers the
    # same facts as the same load through the gRPC client.
    def test_model_folder_loads_through_the_connect_client
      a = ModelFolder.new(dir: FIXTURE, api: @api).load
      b = ModelFolder.new(dir: FIXTURE, api: @api, client: ConnectClient.new(@api)).load
      begin
        assert_equal a.element_count, b.element_count
        assert_equal a.tops.map(&:qualified_name), b.tops.map(&:qualified_name)
        assert_equal a.evaluate("VT::Pump", "self.mass"), b.evaluate("VT::Pump", "self.mass")
        assert_equal Tree.build(model: a).pages.map(&:dir),
                     Tree.build(model: b).pages.map(&:dir)
      ensure
        a.close
        b.close
      end
    end
  end
end
