# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# Env#reqs and the reads the requirement relationship macros share
# (macros/req_index.rb defines the index's shape).
module SysmlPublisher
  module Macros
    class Env
      # reqs is the requirement index, built on first use: one query for
      # every SatisfyRequirementUsage, one for every ConnectionUsage, the
      # derivation connections among them read once with their ends
      # (MC-3, MC-28..MC-32).
      def reqs
        @req_idx ||= build_req_index
      end

      # id_of is the id of the element a query answer names by qualified
      # name (or positional name), "" when the model has no such element:
      # a library requirement a satisfy references is not shown.
      def id_of(qn)
        return "" if qn.nil? || qn.empty?

        r = names.resolve(qn, Element.new(id: "", qualified_name: ""), nil)
        r.id
      rescue Names::UnknownNameError
        ""
      end

      # assumption_text is one assumption constraint's text: its name, a
      # colon and the doc bodies, escaped plain text, when it has a name;
      # the docs alone when it has none; "" when it has neither (MC-31).
      def assumption_text(id)
        name = m.name(id)
        docs = m.docs(id)
        return "" if name.empty? && docs.empty?

        parts = []
        parts << Macros.escape(name) unless name.empty?
        docs.each { |d| parts << Macros.escape(d) }
        return parts[0] if parts.length == 1

        parts[0] + ": " + parts[1..].join(" ")
      end

      private

      def build_req_index
        idx = ReqIndex.new
        sats = m.query(Client.query(where: Client.instance_of("SatisfyRequirementUsage"),
                                    select: ["satisfiedRequirement", "satisfyingFeature"]))
        sats.each do |s|
          req = id_of(s.properties["satisfiedRequirement"])
          next if req.empty? # not an element of this model (a library requirement)

          sat = Satisfy.new(qn: s.id, owner: "", satisfier: "")
          sf = s.properties["satisfyingFeature"]
          unless sf.nil? || sf.empty?
            sid = id_of(sf)
            # A satisfy with no by written answers the Base library's
            # `that` feature as its satisfying feature (OpenSysML nightly
            # 2026-12-15; §13, 22 — v0.13.0 answered it empty). A
            # satisfier outside the model is no satisfier: the satisfy
            # asserts its subject, the element that owns it.
            sat = Satisfy.new(qn: sat.qn, owner: "", satisfier: sid) if m.contains?(sid)
          end
          if sat.satisfier.empty?
            # No by written: the satisfy asserts its subject, which is the
            # element that owns it (`satisfy req;` in a part).
            sat = Satisfy.new(qn: sat.qn, owner: m.owner(s.id).id, satisfier: "")
          end
          idx.satisfies[req] << sat
          sid = sat.satisfier
          sid = sat.owner if sid.empty?
          next if sid.empty?

          idx.satisfying[sid] << req unless idx.satisfying[sid].include?(req)
        end
        cons = m.query(Client.query(where: Client.instance_of("ConnectionUsage")))
        cons.each do |con|
          tp = m.props(con.id, "type")
          next unless ReqIndex.derivation_type?(tp.refs("type"))

          ends = Macros.connector_ends(self, con.id)
          next if ends.length < 2 # an end that connects nothing: not a derivation

          from = end_requirement(ends[0])
          next if from.empty?

          ends[1..].each do |end_|
            to = end_requirement(end_)
            next if to.empty? || to == from

            idx.downstream[from] << to unless idx.downstream[from].include?(to)
            idx.upstream[to] << from unless idx.upstream[to].include?(from)
          end
        end
        idx
      end

      # end_requirement is the requirement an end connects: the last
      # element of its chain, "" when the end connects nothing or names no
      # element of this model.
      def end_requirement(end_)
        return "" if end_.path.empty?

        id = end_.path.last
        return "" unless m.contains?(id)

        id
      end
    end
  end
end
