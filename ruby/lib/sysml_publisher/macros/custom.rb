# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

module SysmlPublisher
  module Macros
    # custom.rb is the caller's own macros (MC-20): Registry#inline and
    # Registry#block, defined in macros.rb, add the caller's macros to a
    # rendering through the same registration path as the built-ins, so
    # failures become placeholders and warnings. A custom macro's body
    # gets a Call: the page's element, the target, name lookup, links,
    # evaluation and warnings, the way the sysml-* macros have them.
    #
    #   registry = Macros.register(reg, model:, pages:, warn:)
    #   registry.inline(ad_registry, "my-macro") do |c|
    #     c.link_to(c.resolve("Things::bolt").id, "the bolt")
    #   end
    #
    # Names are checked (Registry.check_name): a macro name, and never
    # sysml-.
  end
end
