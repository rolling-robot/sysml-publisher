# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# Module SysmlPublisher is the Ruby port of sysml-publish: it turns a folder
# of SysML v2 textual models into a static HTML site, one page per element
# with an AsciiDoc representation (DS-1, DS-2). The model is parsed and held
# by a sysml-grpc service; this tool reads it over the SysML v2 API surface
# (DS-4) and renders with the original Ruby Asciidoctor and native
# extensions.
module SysmlPublisher
end

require "sysml_publisher/config"
require "sysml_publisher/log"
require "sysml_publisher/cli"
