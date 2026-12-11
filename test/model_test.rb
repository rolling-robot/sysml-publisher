# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# The read layer's observability (CLI-6): the model's reads, evaluations
# and queries are visible in the run's log — the slow-call records, and
# the stats every read and query count.
require_relative "test_helper"

module SysmlPublisher
  # Recorder answers the Log shape the model needs: one method per
  # severity, the message and the keyword pairs, kept for the assertions.
  class Recorder
    attr_reader :records

    def initialize
      @records = []
    end

    %i[debug info warn error].each do |sev|
      define_method(sev) do |message = nil, **keywords|
        @records << [sev, message, keywords]
      end
    end
  end

  class ModelTest < Minitest::Test
    def setup
      @dir = Dir.mktmpdir("model-test")
      File.write(File.join(@dir, "m.sysml"), MODEL)
      @rec = Recorder.new
      @model = ModelFolder.new(dir: @dir, api: Servicetest.api, logger: @rec).load
    end

    def teardown
      @model.close rescue nil
      FileUtils.remove_entry(@dir)
    end

    MODEL = <<~'SYSML'
      package M {
        part def P {
          attribute mass : ScalarValues::Real = 1.5;
          rep language "adoc" /* Body. */
        }
      }
    SYSML

    # ER-1: the preflight passing is a record: the address, the service's
    # version and the capabilities it answered — what served the run.
    def test_service_ready_record_names_what_served_the_run
      ready = @rec.records.select { |_sev, msg, _kw| msg == "service ready" }
      assert_equal 1, ready.length
      _sev, _msg, kw = ready[0]
      assert_equal :debug, _sev
      assert_equal Servicetest.api, kw[:address]
      assert !kw[:version].empty?, kw.inspect
      caps = kw[:capabilities].split(",")
      ModelFolder::RequiredCapabilities.each { |c| assert_includes caps, c }
    end

    # CLI-6: a read that took slow_ms or longer is a DEBUG record with the
    # element's qualified name, the properties it was about, and the
    # duration. The threshold is lowered, so the read is "slow"; the read
    # is the model's real one, over the real service.
    def test_slow_read_record_carries_the_element_and_its_properties
      @model.slow_ms = 0
      @rec = Recorder.new
      @model.logger = @rec
      @model.props("M::P", "shortName")
      reads = @rec.records.select { |_sev, msg, _kw| msg == "slow read" }
      assert_equal 1, reads.length
      _sev, _msg, kw = reads[0]
      assert_equal :debug, _sev
      assert_equal "M::P", kw[:element]
      assert_equal "shortName", kw[:properties]
      assert kw[:duration], kw.inspect
    end

    def test_slow_evaluate_record_carries_the_subject_and_expression
      @model.slow_ms = 0
      @model.logger = @rec
      before = @rec.records.length
      @model.evaluate("M::P", "self.mass")
      @rec.records.drop(before).each do |sev, msg, kw|
        assert_equal :debug, sev
        assert_equal "slow evaluate", msg
        assert_equal "M::P", kw[:element]
        assert_equal "self.mass", kw[:expression]
        assert kw[:duration], kw.inspect
      end
      assert @rec.records.length > before, "an evaluation over the threshold is a record"
    end

    def test_slow_query_record_carries_its_duration
      @model.slow_ms = 0
      @model.logger = @rec
      before = @rec.records.length
      @model.query(Client.query(where: Client.instance_of("TextualRepresentation")))
      @rec.records.drop(before).each do |sev, msg, kw|
        assert_equal :debug, sev
        assert_equal "slow query", msg
        assert kw[:duration], kw.inspect
      end
      assert @rec.records.length > before, "a query over the threshold is a record"
    end

    # CLI-6: below the threshold, no record: the model without a logger is
    # silent, and a fast service does not log per call.
    def test_no_slow_record_below_the_threshold
      @model.slow_ms = Model::SlowMs
      @model.logger = @rec
      @model.query(Client.query(where: Client.instance_of("TextualRepresentation")))
      @model.props("M::P", "name")
      refute @rec.records.any? { |_sev, msg, _kw| msg.start_with?("slow ") }
    end

    # CLI-6: every read and query counts: the stats answer the run's
    # totals, however the reads were asked for. A property the load did
    # not read is one read; asking it again is a hit.
    def test_stats_count_the_reads
      s0 = @model.stats
      @model.props("M::P", "shortName")
      @model.props("M::P", "shortName") # cached: a hit
      s = @model.stats
      assert_equal s0.reads + 1, s.reads
      assert_equal s0.hits + 1, s.hits
    end
  end
end
