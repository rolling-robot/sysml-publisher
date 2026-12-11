# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

module SysmlPublisher
  module Macros
    module Metadata
      # MetadataRef is what a target [<element>::]@<metadata>[::<attribute>]
      # names: metadata applied to an element, and one of its attributes.
      MetadataRef = Data.define(:element, :def_, :usages, :attr)

      # parse_metadata_ref reads a target of the form
      # [<element>::]@<metadata>[::<attribute>]; it is nil, without error,
      # for a target with no @ segment. The element defaults to the page's;
      # the metadata is a metadata def's name or short name; the attribute
      # is one of the def's attributes, its supertypes' included, by name
      # or short name.
      def self.parse_metadata_ref(target, n, e)
        segs = Names::Index.split_qualified(target)
        at = segs.index { |s| s.start_with?("@") }
        return nil if at.nil?

        meta = segs[at].delete_prefix("@")
        if meta.empty? || segs.length > at + 2
          raise Error, "write [<element>::]@<metadata>[::<attribute>]"
        end
        element, element_name = n.id, n.qualified_name
        if at > 0
          quoted = segs[0...at].map { |seg| "'#{seg.gsub("'", "\\\\'")}'" }
          r = e.names.resolve(quoted.join("::"), n, nil)
          element_name = e.names.qualified_name(r.id)
          element = r.id
        end
        def_ = e.md.definition(meta, n)
        usages = e.md.usages(element, def_.id)
        def_name = e.names.name(def_.id)
        if usages.empty?
          raise Error, "#{element_name} has no @#{def_name} metadata"
        end
        ref = MetadataRef.new(element:, def_: def_, usages:, attr: Ref::NO_REF)
        return ref if at == segs.length - 1

        attr_name = segs[at + 1]
        attrs = e.md.attributes(def_.id)
        attrs.each do |a|
          if e.names.names(a.id).include?(attr_name)
            return MetadataRef.new(element:, def_: def_, usages:, attr: a)
          end
        end
        raise Error, "metadata def #{def_name} has no attribute #{attr_name.inspect}"
      end
    end
  end
end
