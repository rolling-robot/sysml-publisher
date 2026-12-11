# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

module SysmlPublisher
  # Config is what the config file may say (CFG-1..CFG-6): an optional TOML
  # file naming the model folder and the service's address, and the site's
  # folder, title and base URL. Keys are strict (CFG-2): anything else is a
  # usage error naming the key, so a misspelled key is reported instead of
  # silently ignored.
  class Config
    # The TOML reader lives beside this file and is required here, so a
    # run that never reads a config never loads it.
    require_relative "toml"
    DefaultConfigFile = "sysml-publish.toml" # read when -config is not given; may be absent (CFG-1)

    # allowed keys of the config file, by section (CFG-2).
    AllowedKeys = { "source" => %w[dir api], "site" => %w[dir title baseURL] }.freeze

    attr_accessor :source_dir, :source_api, :site_dir, :site_title, :site_base_url

    def initialize
      @source_dir = ""
      @source_api = ""
      @site_dir = ""
      @site_title = ""
      @site_base_url = ""
    end

    # Config reads the TOML config file at path. An explicit path (-config)
    # must exist (must_exist); the default file may be absent, which is no
    # config at all. Paths in the file are relative to the working
    # directory, like the flags' values are.
    def self.load(path, must_exist:)
      unless File.file?(path)
        return new unless must_exist

        raise UsageError, "reading the config file: no such file #{path}"
      end
      data = File.read(path)
      raw = Toml.read(data)
    rescue Toml::Error => e
      raise UsageError, "#{path}: #{e.message}"
    else
      c = new
      raw.keys.sort.each do |top|
        want = AllowedKeys[top]
        unless want
          raise UsageError, "#{path}: unknown key #{top.inspect}: want a [source] or [site] section"
        end
        section = raw[top]
        section.keys.sort.each do |key|
          unless want.include?(key)
            raise UsageError, "#{path}: unknown key #{(top + "." + key).inspect}: want one of #{want.join(", ")}"
          end
        end
      end
      c.source_dir = raw.dig("source", "dir") || ""
      c.source_api = raw.dig("source", "api") || ""
      c.site_dir = raw.dig("site", "dir") || ""
      c.site_title = raw.dig("site", "title") || ""
      base_url_set = raw.dig("site").is_a?(Hash) && raw["site"].key?("baseURL")
      c.site_base_url = raw.dig("site", "baseURL") || ""
      # baseURL that is set must be absolute (CFG-5); set to "", it is not.
      if base_url_set && !absolute_url?(c.site_base_url)
        raise UsageError, "#{path}: site.baseURL #{c.site_base_url.inspect} is not an absolute URL"
      end
      c
    end

    def self.absolute_url?(s)
      URI(s).is_a?(URI::Generic) && !URI(s).host.nil? && !URI(s).scheme.nil? && !s.empty?
    rescue URI::Error
      false
    end
  end
end
