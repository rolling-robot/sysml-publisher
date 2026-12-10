# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

module SysmlPublisher
  module Macros
    # The connection machinery the macros share: the ends of a connection
    # or interface, read the same way for sysml-derived-from's derivation
    # connections, sysml-iface-ends, sysml-ifaces and sysml-fig.

    # ConnectorEnd is one end of a connection: name is the end's name
    # (source, supplier), "" when it has none; path is the ids of the
    # features it connects, a chain: engine, air.
    ConnectorEnd = Data.define(:name, :path)

    module_function

    # connector_ends are the ends the element owns, the source first, then
    # the rest in declaration order. The source is the end named source,
    # the name OpenSysML gives the first end of connect a to b and connect
    # (a, b); ends named by an interface def (supplier, consumer) keep the
    # def's order.
    def connector_ends(env, id)
      p = env.m.props(id, "ownedFeature")
      ends = []
      p.refs("ownedFeature").each do |f|
        fp = env.m.props(f.id, "isEnd", "name", "ownedReferenceSubsetting")
        next unless fp.bool("isEnd")

        ce = ConnectorEnd.new(name: fp.str("name"), path: [])
        fp.refs("ownedReferenceSubsetting").each do |rs|
          rp = env.m.props(rs.id, "referencedFeature")
          ref = rp.ref("referencedFeature").id
          cp = env.m.props(ref, "chainingFeature")
          chain = cp.refs("chainingFeature")
          ce = ConnectorEnd.new(name: ce.name,
                                path: chain.empty? ? [ref] : chain.map(&:id))
        end
        ends << ce
      end
      ends.each_with_index do |end_, i|
        if end_.name == "source" && i.positive?
          ends = ([end_] + ends[0...i] + ends[(i + 1)..])
          break
        end
      end
      ends
    end

    # owners are the elements that own id, outermost first, up to a
    # top-level element: the root namespace, which has no owner, is left
    # out.
    def owners(env, id)
      out = []
      loop do
        o = env.m.owner(id)
        return out if o.id.empty?

        oo = env.m.owner(o.id)
        return out if oo.id.empty? # o is the root namespace

        out.unshift(o.id)
        id = o.id
      end
    end
  end
end
