# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

module SysmlPublisher
  module Macros
    # MetadataTable is the block macro sysml-metadata-table::<metadata
    # def>[], replaced by a table of the attributes of that metadata on
    # the element whose context the macro runs in: each attribute's name
    # and value, the metadata def's value where the element binds none
    # (MC-13).
    MetadataTable = "sysml-metadata-table"

    # MetadataTableRole is the role of the block holding the tables, for
    # styling.
    MetadataTableRole = "sysml-metadata-table"

    def self.register_metadata_table(reg)
      md = reg.env.md
      Registry.register_block(reg.ad_registry, reg.env, MetadataTable, [], nil,
                              lambda do |c|
                                def_ = md.definition(c.target, c.element)
                                usages = md.usages(c.element.id, def_.id)
                                next nil if usages.empty? # the element has no such metadata

                                attrs = md.attributes(def_.id)
                                # One table per usage; an element rarely carries
                                # the same metadata twice, so they share an open
                                # block.
                                block = Asciidoctor::Block.new(c.parent, :open, attributes: { "role" => MetadataTableRole })
                                usages.each do |u|
                                  block << md.table(block, def_, u, attrs)
                                end
                                block
                              end)
    end

    module Metadata
      class Index
        # table is the attribute table of usage u, titled with the
        # metadata def's name.
        def table(parent, def_, u, attrs)
          tbl, row, finish = Macros.open_table(parent)
          tbl.title = Macros.passthrough(Macros.escape(@names.name(def_.id)))
          row.call(:head, "Attribute", "Value")
          attrs.each do |a|
            value = +"<span class=\"no-value\">#{Macros.escape(NoValue)}</span>"
            expr = self.value(u.id, a.id)
            unless expr.empty?
              value = Macros.escape(value_text(expr))
            end
            name = @names.name(a.id)
            row.call(:body, Macros.passthrough(Macros.escape(name)), Macros.passthrough(value))
          end
          finish.call
          tbl
        end
      end
    end
  end
end
