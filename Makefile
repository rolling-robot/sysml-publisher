# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

.PHONY: vscode-build vscode-package

vscode-build:
	cd editors/vscode && npm run build

vscode-package:
	cd editors/vscode && npm run package
