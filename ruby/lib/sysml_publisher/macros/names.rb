# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

module SysmlPublisher
  module Macros
    module Names
      # err_no_such_name matches the error resolve raises when nothing is
      # called that name, so a caller can try another reading of it (an
      # element kind, for one).
      class UnknownNameError < Error
        attr_reader :name

        def initialize(name)
          @name = name
          super("the model has no element named #{name.inspect}")
        end
      end

      # Index finds the element a macro names, the way a SysML reference is
      # read: every segment of a qualified name may be a name or a short
      # name. It reads the model through props and query (DS-4).
      class Index
        def initialize(m)
          @m = m
          @tops = m.tops
          @by_name = {} # the elements a query found with a name or short name
        end

        # names are the name and the short name of an element (a
        # redefinition borrows the redefined feature's name).
        def names(id)
          p = @m.props(id, "name", "shortName")
          out = []
          [p.str("name"), p.element.name, p.str("shortName")].each do |n|
            out << n if !n.empty? && !out.include?(n)
          end
          out
        end

        # resolve finds the one element name refers to, seen from the page
        # of n, among the elements accept allows (nil allows all):
        #
        #  1. as a qualified name from the top of the model
        #     (Vehicles::Wheel);
        #  2. inside the page's element, then inside each element around
        #     it;
        #  3. as a standard-library element's qualified name
        #     (ScalarValues::Real);
        #  4. as a plain name or short name only one element has.
        #
        # Each segment of a qualified name may be a name or a short name,
        # quoted or not. An unknown name raises UnknownNameError.
        def resolve(name, n, accept)
          accept ||= ->(_r) { true }
          segs = self.class.split_qualified(name)
          keep = lambda do |refs|
            out = []
            refs.each do |r|
              out << r if accept.call(r) && !out.include?(r)
            end
            out
          end
          tries = lambda do |yielder|
            yielder.call(walk(@tops, segs))
            scope = n.id
            until scope.empty?
              begin
                members = @m.members(scope)
              rescue Model::NoSuchElementError
                scope = ""
                next
              end
              yielder.call(walk(members, segs))
              owner = @m.owner(scope)
              scope = owner.id
            end
            yielder.call(library(name))
            yielder.call(named(segs[0])) if segs.length == 1
          end
          answer = nil
          tries.call(lambda do |refs|
            next :stop if answer

            refs = keep.call(refs || [])
            if refs.length == 1
              answer = refs[0]
              :stop
            elsif refs.length > 1
              qns = refs.map { |r| qualified_name_or(r.id) }
              raise Error, "#{name.inspect} names several elements (#{qns.join(', ')}); use a qualified name"
            end
          end)
          return answer if answer

          raise UnknownNameError, name
        end

        # walk follows segs from the elements start: the first segment
        # names one of them, each later one a member of the element
        # before.
        def walk(start, segs)
          cur = start
          segs.each_with_index do |seg, i|
            next_elements = []
            cur.each do |r|
              ns = names(r.id)
              next_elements << r if ns.include?(seg) && !next_elements.include?(r)
            end
            return next_elements if i == segs.length - 1 || next_elements.empty?

            cur = next_elements.flat_map { |r| @m.members(r.id) }
          end
          []
        end

        # library is the standard-library element with that qualified name,
        # if any: the model reads library elements by qualified name.
        def library(name)
          return [] unless name.include?("::")

          p = @m.props(name, "owner")
          return [] unless p.element.qualified_name == name # read by another kind of id

          [p.element]
        rescue Model::NoSuchElementError
          []
        end

        # named are the model's elements whose name or short name is name,
        # in model order.
        def named(name)
          return @by_name[name] if @by_name.key?(name)

          els = @m.query(Client.query(where: Client.any(
            Client.equals("name", name), Client.equals("shortName", name)
          )))
          refs = els.map { |e| @m.props(e.id, "owner").element }
          @by_name[name] = refs
          refs
        end

        # name is the element's name, as declared, without quotes;
        # UnnamedName when it has none.
        def name(id)
          n = @m.name(id)
          n.empty? ? Model::UnnamedName : n
        end

        # qualified_name is the element's qualified name, or its
        # positional name.
        def qualified_name(id)
          @m.qualified_name(id)
        end

        # qualified_name_or is the element's qualified (or positional)
        # name, or its id when that cannot be read: what messages name it
        # by.
        def qualified_name_or(id)
          qn = @m.qualified_name(id)
          qn.empty? ? id : qn
        rescue Error
          id
        end

        # split_qualified splits a qualified name at "::" outside quotes
        # and unquotes each segment: Vehicles::'front wheel' gives
        # Vehicles, front wheel.
        def self.split_qualified(name)
          segs = []
          cur = +""
          quoted = false
          i = 0
          while i < name.length
            c = name[i]
            if c == "'"
              quoted = !quoted
            elsif c == "\\" && quoted && i + 1 < name.length
              i += 1
              cur << name[i]
            elsif c == ":" && !quoted && name[i, 2] == "::"
              segs << cur
              cur = +""
              i += 1
            else
              cur << c
            end
            i += 1
          end
          segs << cur
          segs
        end
      end

      # name_target is the element a sysml-name target names: an element
      # (MC-15), or metadata applied to an element and one of its
      # attributes, written [<element>::]@<metadata>[::<attribute>]
      # (MC-8): the metadata def, or the attribute.
      def self.name_target(target, n, e)
        ref = Metadata.parse_metadata_ref(target, n, e)
        if ref.nil?
          r = e.names.resolve(target, n, nil)
          r.id
        elsif ref.attr.id.empty?
          ref.def_.id
        else
          ref.attr.id
        end
      end
    end
  end
end
