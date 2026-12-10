# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

module SysmlPublisher
  # Toml reads the strict subset of TOML the config file uses: a document of
  # tables (`[source]`), whose values are strings. Anything else — arrays,
  # numbers, booleans, inline tables, multiline strings — is not a setting
  # this tool reads, and is refused rather than guessed (CFG-1..CFG-6).
  #
  # The parser is deliberately small: the schema is checked strictly by
  # Config, so the reader's job is to refuse what it cannot answer exactly.
  module Toml
    # Error is a file the reader cannot answer exactly.
    class Error < StandardError; end

    # read parses data as that subset and answers a Hash of
    # {String section => {String key => String value}}. error carries the
    # 1-based line when it can name one.
    def self.read(data)
      tables = {}
      current = nil
      data.split("\n", -1).each_with_index do |raw, i|
        line_no = i + 1
        line = raw.sub(/(^|[^\\])#.*$/, '\1').strip
        next if line.empty?

        if (m = line.match(/\A\[([^\]]*)\]\z/))
          name = m[1].strip
          raise Error, "line #{line_no}: not a bare table name" unless name.match?(/\A[A-Za-z0-9_-]+\z/)

          current = tables[name] ||= {}
          next
        end
        section = current
        if section.nil?
          raise Error, "line #{line_no}: setting outside a table; write [source] or [site] first"
        end
        m = line.match(/\A([A-Za-z0-9_-]+)\s*=\s*(.*)\z/)
        raise Error, "line #{line_no}: not a key = value setting" unless m

        section[m[1]] = parse_value(m[2], line_no)
      end
      tables
    end

    def self.parse_value(text, line_no)
      text = text.strip
      if (m = text.match(/\A"((?:[^"\\]|\\.)*)"\z/))
        return unescape(m[1], line_no)
      end
      raise Error, "line #{line_no}: only a quoted string is a value here, got %s" % text
    end

    ESCAPES = { "b" => "\b", "t" => "\t", "n" => "\n", "f" => "\f", "r" => "\r", '"' => '"', "\\" => "\\" }.freeze

    def self.unescape(s, line_no)
      s.gsub(/\\(.)/) do
        c = Regexp.last_match(1)
        raise Error, "line #{line_no}: unknown escape \\#{c}" unless ESCAPES.key?(c)

        ESCAPES[c]
      end
    end
  end
end
