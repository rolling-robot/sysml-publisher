# frozen_string_literal: true

source "https://rubygems.org"

gem "asciidoctor", "~> 2.0.26"
gem "grpc", "~> 1.86"
# grpc 1.86 admits google-protobuf < 5, but its service DSL expects
# marshal/unmarshal methods that modern protobuf no longer has; pin the
# version the pairing is tested against.
gem "google-protobuf", "4.32.1"

group :development, :test do
  gem "grpc-tools", "~> 1.86" # regenerates lib/sysml_publisher/grpc from OpenSysML's sysml.proto
  gem "minitest", "~> 5.27"
  gem "rake", "~> 13"
end
