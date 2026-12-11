# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# The sysml-* macros: the shared machinery, the name index, the metadata
# index, and one file per macro. Registry#register (macros/macros.rb)
# calls each macro's Macros.register_<name> function; the files below
# define them. Stage 5 covers name, short-name, qualified-name, doc,
# member-list, metadata-table, value-table, value; stage 6 adds rep.
# The remaining macros (requirements, ifaces, fig, view, catalog) arrive
# in stages 6-7; calling one gives the macro text unchanged, as
# Asciidoctor leaves unknown macros.
require "sysml_publisher/macros/macros"
require "sysml_publisher/macros/names"
require "sysml_publisher/macros/metadata"
require "sysml_publisher/macros/metadata_ref"
require "sysml_publisher/macros/kinds"
require "sysml_publisher/macros/name"
require "sysml_publisher/macros/rep"
require "sysml_publisher/macros/connections"
require "sysml_publisher/macros/req_index"
require "sysml_publisher/macros/req_env"
require "sysml_publisher/macros/requirements"
require "sysml_publisher/macros/satisfies"
require "sysml_publisher/macros/iface_ends"
require "sysml_publisher/macros/ifaces"
require "sysml_publisher/macros/fig"
require "sysml_publisher/macros/view"
require "sysml_publisher/macros/catalog"
require "sysml_publisher/macros/member_list"
require "sysml_publisher/macros/metadata_table"
require "sysml_publisher/macros/value_table"
require "sysml_publisher/macros/value"

module SysmlPublisher
  module Macros
    # Builtin is the macro names this tool registers. The prefix is not
    # reserved against the user (MC-1): a macro of the user's own (MC-35)
    # may be named sysml-* too — but one of these would shadow a built-in,
    # and Registry#inline and Registry#block refuse it (CLI-10, MC-35).
    Builtin = [
      Name, ShortName, QualifiedName, Doc, Rep, MemberList, IfaceEnds,
      Ifaces, Fig, View, Catalog, MetadataTable, ValueTable, Value,
      DerivedFrom, Derives, SatisfiedBy, Satisfies, Assumptions
    ].freeze

    # load_file evaluates the Ruby file of the user's own macros (CLI-10)
    # with registry as its context: the file registers macros of its own
    # with inline and block (MC-35), which behave like the sysml-* ones.
    # An error the file raises is the run's failure, named by the file; a
    # name that shadows a built-in is refused there (MC-35). SyntaxError
    # and LoadError are ScriptErrors, not StandardErrors.
    def self.load_file(path, registry)
      registry.instance_eval(File.read(path), path)
    rescue StandardError, ScriptError => e
      raise Error, "loading the macros file #{path}: #{e.message}"
    end
  end
end
