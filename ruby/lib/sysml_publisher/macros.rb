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
