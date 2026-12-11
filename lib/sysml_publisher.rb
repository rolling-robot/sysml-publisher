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

# The generated gRPC stubs require "sysml_pb" by bare name; their folder is
# on the load path first.
$LOAD_PATH.unshift(File.expand_path("sysml_publisher/grpc", __dir__))
require "sysml_publisher/grpc/sysml_services_pb"

require "sysml_publisher/errors"
require "sysml_publisher/config"
require "sysml_publisher/log"
require "sysml_publisher/service"
require "sysml_publisher/client"
require "sysml_publisher/connect_client"
require "sysml_publisher/connect_transport"
require "sysml_publisher/model"
require "sysml_publisher/model_folder"
require "sysml_publisher/tree"
require "sysml_publisher/icon"
require "sysml_publisher/macros"
require "sysml_publisher/render"
require "sysml_publisher/site"
require "sysml_publisher/views"
require "sysml_publisher/serve"
require "sysml_publisher/cli"
