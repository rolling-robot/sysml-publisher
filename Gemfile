# frozen_string_literal: true

source "https://rubygems.org"

gem "asciidoctor", "~> 2.0.26"
gem "grpc", "~> 1.86"
# grpc 1.86 admits google-protobuf < 5, but its service DSL expects
# marshal/unmarshal methods that modern protobuf no longer has; pin the
# version the pairing is tested against.
gem "google-protobuf", "4.32.1"
# The Connect client (DS-5): the service's HTTP+JSON surface, so a run
# needs no native gems — the WASM pipeline's client and, over CRuby, an
# alternative to grpc/google-protobuf. Pure Ruby, zero runtime deps.
gem "connectrpc", "~> 0.5.1"
# Demoted from Ruby's default gems (base64 in 3.4, logger promised out
# in 4.0; base64 is absent from the slim Docker image's Ruby): declared,
# so the gem set is what the code requires, wherever it runs.
gem "base64"
gem "logger"
# The live preview's HTTP server (CLI-11): not in Ruby 3.4's bundled set.
gem "webrick"

group :development, :test do
  gem "grpc-tools", "~> 1.86" # regenerates lib/sysml_publisher/grpc from OpenSysML's sysml.proto
  gem "minitest", "~> 5.27"
  gem "rake", "~> 13"
end
