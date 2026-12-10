# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

module SysmlPublisher
  module Macros
    # Ifaces is the block macro sysml-ifaces::[<element>][], replaced by a
    # bullet list of the interfaces and connections the target's owned
    # ports are on (MC-23): each item one connection, by name, -> , and
    # the distinct part(s) on the other ends. Without a target the page's
    # element is used; a target is read as sysml-name reads it (MC-8,
    # MC-15). The model is searched once, a reverse index of ports to
    # connections built on first use and shared by every page (MC-3). The
    # attribute name says how the connection and the partner parts are
    # named, as sysml-iface-ends' name does: short (the default) uses each
    # element's short name when it has one, else its name; long always the
    # name.
    Ifaces = "sysml-ifaces"

    # IfacesRole is the role of the list, for styling.
    IfacesRole = "sysml-ifaces"

    def self.register_ifaces(reg)
      Registry.register_block(reg.ad_registry, reg.env, Ifaces, ["rep"],
                              lambda do |name, sep, target, attrs|
                                parts = []
                                language = Members.attr_language(attrs, "rep")
                                parts << "rep=#{language}" unless language.empty?
                                nm = Ends.attr(attrs, "name")
                                parts << "name=#{nm}" unless nm.empty?
                                attrs_text = parts.empty? ? "[]" : "[#{parts.join(', ')}]"
                                "#{name}#{sep}#{target}#{attrs_text}"
                              end,
                              lambda do |c|
                                seg_name = Ends.parse_segment_name(Ends.attr(c.attrs, "name"))
                                id, name = c.element.id, c.element.qualified_name
                                unless c.target.empty?
                                  id = Names.name_target(c.target, c.element, c.e)
                                  name = c.e.names.qualified_name(id)
                                end
                                metaclass = c.model.props(id).element.metaclass
                                unless Ports.part_like?(metaclass)
                                  raise Error, "#{name} is not a part (#{Macros.indefinite(metaclass)} #{metaclass}); name a part"
                                end
                                ports = Ports.ports_of(c.model, id)
                                cons = c.e.connections_through(id, ports)
                                next nil if cons.empty? # no connections; the macro line is dropped

                                rep = Members::RepItems.new(c.attrs)
                                list = Asciidoctor::List.new(c.parent, :ulist)
                                list.update_attributes("role" => IfacesRole)
                                cons.each do |con|
                                  text = ""
                                  from_rep = false
                                  if rep.enabled?
                                    text = rep.text(c.e, con.id)
                                    if text.empty?
                                      rep.missed
                                    else
                                      from_rep = true
                                    end
                                  end
                                  if text.empty?
                                    partners = Ports.partners_of(c.e, con, ports)
                                    text = Ends.iface_text(c.parent, c.page, con, partners, c.e, seg_name)
                                  end
                                  list << Members.add_item(list, con.id, text, from_rep)
                                end
                                if (msg = rep.warning) != ""
                                  c.e.emit(Warning.of(c.page.qualified_name, c.macro, msg))
                                end
                                list
                              end)
    end

    module Ports
      module_function

      # part_like? is whether elements of metaclass type own ports: a part
      # or a part definition. A package, an interface, a connection and
      # more are not.
      def part_like?(metaclass)
        %w[PartUsage PartDefinition].include?(metaclass)
      end

      # ports_of are the owned ports of element id: its owned members whose
      # metaclass is PortUsage, in declaration order.
      def ports_of(m, id)
        m.members(id).select { |r| r.metaclass == "PortUsage" }.map(&:id)
      end

      # partners_of are the parts on the other ends of con, distinct: the
      # ends that reference none of the target's ports, each the owner of
      # the end's leaf feature, deduplicated. A self-loop, all ends on the
      # target's own ports, gives none.
      def partners_of(e, con, ports)
        target_ports = ports.to_h { |p| [p, true] }
        out = []
        con.ends.each do |end_|
          next if end_.path.any? { |id| target_ports[id] }
          next if end_.path.empty? # an interface def's end connects nothing

          owner_chain = Macros.owners(e, end_.path.last)
          next if owner_chain.empty?

          part = owner_chain.last
          out << part unless out.include?(part)
        end
        out
      end
    end
  end
end

# The connection index (Env#connections_through): one query for every
# ConnectionUsage and InterfaceUsage, each read once with its ends, and the
# reverse index of element ids in end paths to connections, so a target's
# ports find the connections through them without walking the model per
# page (MC-3).
module SysmlPublisher
  module Macros
    # IfaceConn is one connection the target's ports are on: id, meta the
    # connection's metaclass (ConnectionUsage or InterfaceUsage), ends.
    IfaceConn = Data.define(:id, :meta, :ends)

    class Env
      # connections_through are the connections any of the target's ports
      # is on, each once, in model order.
      def connections_through(id, ports)
        idx = conns
        seen = {}
        ids = []
        ports.each do |port|
          idx.through[port]&.each do |cid|
            next if seen[cid]

            seen[cid] = true
            ids << cid
          end
        end
        ids.map { |cid| idx.by_id[cid] } # the query's declaration order
      end

      private

      # conns is the connection index, built on first use (MC-3).
      def conns
        @conn_idx ||= build_conn_index
      end

      def build_conn_index
        idx = ConnIndex.new
        els = m.query(Client.query(where: Client.instance_of("ConnectionUsage", "InterfaceUsage")))
        els.each do |q|
          cid = m.props(q.id, "owner").element.id
          ends = Macros.connector_ends(self, cid)
          con = IfaceConn.new(id: cid, meta: q.type, ends: ends)
          idx.by_id[cid] = con
          ends.each do |end_|
            end_.path.each do |pid|
              idx.through[pid] << con.id unless idx.through[pid].include?(con.id)
            end
          end
        end
        idx
      end
    end

    # ConnIndex maps each connection id to itself and each element id in a
    # connection's end paths to the connections whose ends reference it.
    class ConnIndex
      attr_reader :by_id, :through

      def initialize
        @by_id = {}
        @through = Hash.new { |h, k| h[k] = [] }
      end
    end
  end
end
