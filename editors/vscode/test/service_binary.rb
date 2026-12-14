# service_binary.rb — prints the sysml-grpc binary the integration
# tests name by the sysmlGrpcPath setting: the repo's own rule
# (Service.service_binary — the binary found on PATH, else one built
# from the OpenSysML checkout into the cache). No service is started
# here: starting one is the extension's own act (EX-5), which the
# tests pin — the extension runs this binary and stops it with the
# preview.

require "sysml_publisher"

$stdout.sync = true
print SysmlPublisher::Service.service_binary
