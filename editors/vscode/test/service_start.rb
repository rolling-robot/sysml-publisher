# service_start.rb — the integration tests' service: the repo's own
# Service.start (the CLI's -api local), one sysml-grpc whose address is
# printed on stdout and which is stopped by SIGTERM. It is the tests'
# external service — the extension never starts or stops one (EX-5).
# The stop itself is Service.start's at_exit: a trap cannot run the
# stop lambda in its own context (a Timeout inside a trap raises
# ThreadError), and exit runs at_exit in the main thread's.

require "sysml_publisher"

address, _stop = SysmlPublisher::Service.start
$stdout.sync = true
puts address
%w[TERM INT].each { |signal| Signal.trap(signal) { exit } }
sleep
