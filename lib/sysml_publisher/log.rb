# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

require "logger"
require "json"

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

  # Formatters write one log record — a [message, keywords] pair from
  # Log, or a plain message — as text or JSON. A keyword value is
  # formatted as it reads: strings and numbers as themselves, the rest
  # as its text. They are Log's own (the CLI's make_logger names them,
  # and the WASM engine's driver builds a JSON one), not the CLI's
  # alone.
  module Formatters
    module_function

    def text(severity, _time, _progname, msg)
      message, keywords = unpack(msg)
      line = keywords.map { |k, v| "#{k}=#{value(v)}" }.join(" ")
      %(level=#{severity} msg=#{quote(message)}) + (line.empty? ? "" : " #{line}") + "\n"
    end

    def quote(s)
      s.match?(/[\s"=]/) ? s.inspect : s
    end

    def json(severity, time, _progname, msg)
      require "json"
      message, keywords = unpack(msg)
      # The values go into JSON as they are: JSON.generate does its
      # own quoting, so a string keyword must not be inspected first —
      # an inspected string would arrive double-quoted, its value
      # carrying literal quote marks (a diagnostic's "file:line" is
      # one; a consumer matching on it would never match).
      JSON.generate({ level: severity.downcase, time: time.utc.strftime("%Y-%m-%dT%H:%M:%SZ"), msg: message }
        .merge(keywords.transform_values { |v| raw_value(v) })) + "\n"
    end

    def unpack(msg)
      msg.is_a?(Array) && msg[1].is_a?(Hash) ? msg : [msg.to_s, {}]
    end

    def value(v)
      case v
      when String, Integer, Float, true, false, nil then v.inspect
      else v.to_s
      end
    end

    # raw_value is a keyword's value as the JSON record carries it:
    # strings, numbers, booleans and nil as themselves, the rest as
    # its text.
    def raw_value(v)
      case v
      when String, Integer, Float, true, false, nil then v
      else v.to_s
      end
    end

    # The formatters as Logger wants them: level, time, progname, msg.
    Text = method(:text)
    Json = method(:json)
  end
end
