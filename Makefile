# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

.PHONY: vscode-build vscode-package test vscode-test vscode-test-unit vscode-test-integration

vscode-build:
	cd editors/vscode && npm run build

vscode-package:
	cd editors/vscode && npm run package

# The Ruby suite: Minitest over the real stack (a sysml-grpc is started
# or found; nothing to obtain, the suite skips naming the reason).
test:
	bundle exec rake test

# The extension's suite: unit in plain node, then integration over the
# real stack (test:integration rebuilds the bundle and the assets
# first — a stale dist/ or ruby/ is never the problem).
vscode-test:
	cd editors/vscode && npm test

vscode-test-unit:
	cd editors/vscode && npm run test:unit

vscode-test-integration:
	cd editors/vscode && npm run test:integration
