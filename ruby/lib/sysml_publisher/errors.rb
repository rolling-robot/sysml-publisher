# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

module SysmlPublisher
  # Error is a failure the tool reports; a UsageError is one the user caused
  # and is reported without a backtrace, at exit 2.
  class Error < StandardError; end
  class UsageError < Error; end

  # DiagnosticsError reports a model with errors (ER-2).
  class DiagnosticsError < Error
    attr_reader :errors

    def initialize(errors)
      @errors = errors
      super(format("model has %d error(s):\n%s", errors.length, errors.join("\n")))
    end
  end

  # ErrNoModelFiles is raised when the model folder holds no model files (ER-3).
  class ErrNoModelFiles < Error
    def initialize(dir)
      super("no model files in #{dir}")
    end
  end
end
