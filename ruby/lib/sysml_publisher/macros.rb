# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# The sysml-* macros: the shared machinery, the name index, the metadata
# index, and one file per macro. Registry#register (macros/macros.rb)
# calls each macro's Macros.register_<name> function; the files below
# define them. The first pass covers (stage 5): name, short-name,
# qualified-name, doc, member-list, metadata-table, value-table, value.
# The remaining macros (rep, requirements, ifaces, fig, view, catalog)
# arrive in stages 6-7; calling one gives the macro text unchanged, as
# Asciidoctor leaves unknown macros.
require "sysml_publisher/macros/macros"
require "sysml_publisher/macros/names"
require "sysml_publisher/macros/metadata"
require "sysml_publisher/macros/metadata_ref"
require "sysml_publisher/macros/kinds"
require "sysml_publisher/macros/name"
require "sysml_publisher/macros/member_list"
require "sysml_publisher/macros/metadata_table"
require "sysml_publisher/macros/value_table"
require "sysml_publisher/macros/value"
require "sysml_publisher/macros/custom"
