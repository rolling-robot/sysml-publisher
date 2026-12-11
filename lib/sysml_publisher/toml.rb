# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

module SysmlPublisher
  # Toml reads the strict subset of TOML the config file uses: a document of
  # tables (`[source]`), whose values are strings, or arrays of strings
  # (single-line, as =macros.file= is). Anything else — numbers, booleans,
  # inline tables, multiline strings — is not a setting this tool reads,
  # and is refused rather than guessed (CFG-1..CFG-7).
  #
  # The parser is deliberately small: the schema is checked strictly by
  # Config, so the reader's job is to refuse what it cannot answer exactly.
  module Toml
    # Error is a file the reader cannot answer exactly.
    class Error < StandardError; end

    # read parses data as that subset and answers a Hash of
    # {String section => {String key => String or Array<String> value}}.
    # error carries the 1-based line when it can name one.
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
      if (m = text.match(/\A\[(.*)\]\z/))
        return parse_array(m[1], line_no)
      end
      raise Error,
            "line #{line_no}: only a quoted string, or an array of them on one line, is a value here, got %s" % text
    end

    # parse_array is a single-line TOML array of strings:
    # ["a.rb", "b.rb"]. The elements are double- or single-quoted strings
    # separated by commas; a trailing comma is allowed. Anything else — an
    # empty element, another kind of value, an array over several lines —
    # is refused.
    def self.parse_array(text, line_no)
      return [] if text.strip.empty?

      items = text.split(",", -1).map(&:strip)
      if items.last.empty?
        raise Error, "line #{line_no}: an empty array element" if items.length == 1

        items.pop # a trailing comma is allowed
      end
      items.map do |item|
        if (m = item.match(/\A"((?:[^"\\]|\\.)*)"\z/))
          unescape(m[1], line_no)
        elsif (m = item.match(/\A'([^']*)'\z/))
          m[1] # a literal string carries no escapes
        else
          raise Error, "line #{line_no}: only quoted strings are array elements, got #{item}"
        end
      end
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
