# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

require "logger"

module SysmlPublisher
  # Log is a structured logger with slog's record shape: a message and
  # keyword pairs, written text or JSON by the CLI's formatters. Packages
  # receive one through their options and never log errors — they raise;
  # the CLI logs every error exactly once.
  class Log < Logger
    %i[debug info warn error].each do |level|
      define_method(level) do |message = nil, **keywords, &block|
        super(message && keywords.empty? ? message : [message.to_s, keywords], &block)
      end
    end

    %i[debug? info? warn? error?].each do |q|
      alias_method q, q # Logger already answers them
    end
  end
end
