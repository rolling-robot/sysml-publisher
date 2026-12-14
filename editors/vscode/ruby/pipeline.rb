# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# pipeline.rb — the WASM engine's publish loop, run inside the
# extension's Ruby VM (DS-5, EX-5): a model folder over the Connect
# client, a page tree, Asciidoctor, site files through WASI. The
# extension's Node side serves the site folder and watches the model;
# this side publishes and reports — every message one NDJSON record on
# stdout in the CLI's shape (CLI-6: level, time, msg, the keyword
# pairs), so the extension parses it with the parser it uses for the
# command line's runs.
#
# The workspace folder is preopened at /workspace; paths below are
# workspace-relative, exactly as the command line's cwd-relative ones
# are, so the manifest's file entries and the diagnostics' locations
# resolve the same way. Settings arrive through ENV, one per value;
# a settings change is a restart (a fresh VM re-reads them), the way a
# restarted run re-reads its config file.
#
# Publish rules (EX-6) are the CLI's own (CLI-11): a successful publish
# writes the site and reports `site published` (first) or `site
# republished` (after); a failed republish writes nothing and keeps the
# published site, reporting its model errors as `model error` records
# and `republishing failed`; a first publish that fails reports
# `publishing failed` and the site is never shown as served. Only
# a report, never a raise: the VM lives across publishes, and the
# extension's failure state comes from the records.

$stdout.sync = true
$stderr.sync = true

# The pure path: no generated stubs, no native gems. The load paths are
# the extension's bundled assets (/app): the tool's lib and the two
# gems the pipeline needs (asciidoctor, connectrpc). The views render
# with the service's own answers where they can (EX-9): mermaid,
# plantuml and d2 are only RenderView calls; dot and drawio are posts
# to the extension host's renderer bridge (EX-10), which runs their
# programs, unless no bridge serves the run (a host without the
# settings' programs is the bridge's answers, the CLI's rules).
$LOAD_PATH.unshift "/app/lib"
$LOAD_PATH.unshift "/app"
Dir["/app/gems/*/lib"].each { |path| $LOAD_PATH.unshift path }

%w[
  sysml_publisher/errors
  sysml_publisher/client
  sysml_publisher/connect_client
  sysml_publisher/log
  sysml_publisher/model
  sysml_publisher/model_folder
  sysml_publisher/tree
  sysml_publisher/icon
  sysml_publisher/macros
  sysml_publisher/render
  sysml_publisher/views
  sysml_publisher/site
].each { |file| require file }

# The bridge client (EX-10), the extension's own: the engine's procs
# for the program renders the host runs.
require "bridge"

Dir.chdir("/workspace")

module SysmlPreview
  API = ENV.fetch("SYSML_API")
  MODEL_DIR = ENV["SYSML_MODEL_DIR"].to_s
  SITE_DIR = ENV["SYSML_SITE_DIR"].to_s
  # The title the config file named, or the site's own default (CFG-4).
  TITLE = ENV["SYSML_TITLE"].to_s.empty? ? "Model documentation" : ENV["SYSML_TITLE"].to_s
  BASE_URL = ENV["SYSML_BASE_URL"].to_s
  PREVIEW_URL = ENV["SYSML_PREVIEW_URL"].to_s
  # The views' procs (EX-9, EX-10): the engine runs no programs, so
  # without a bridge dot's layout fails naming the way out and a drawio
  # rendering is its source; the service-written renderers (mermaid,
  # plantuml, d2) render through the service. With the extension host's
  # renderer bridge (its address by ENV), dot and drawio render through
  # it — the host runs their programs.
  VIEWS_PROCS = if ENV["SYSML_RENDER_BRIDGE"].to_s.empty?
                  SysmlPublisher::Views::NoPrograms.new
                else
                  SysmlPreview::Bridge.new(ENV.fetch("SYSML_RENDER_BRIDGE"))
                end
  # The workspace's plugins directory (EX-7): every .rb in it, sorted,
  # is a user macros file (CLI-10, MC-35), evaluated with the macros'
  # registry as its context; none when the directory is absent. A file
  # that raises fails the publish, named by the file (MC-35); a macro
  # that fails mid-render is a placeholder and a warning (MC-19).
  MACROS_DIR = ENV["SYSML_MACROS_DIR"].to_s
  # The verbose setting (CLI-6's -v): the engine's DEBUG records — the
  # preflight's `service ready`, the model's slow reads, the page and
  # stage durations — join the stream when it is set.
  VERBOSE = ENV["SYSML_VERBOSE"] == "1"
  # The run's logger (CLI-6): the CLI's JSON formatter over stdout, the
  # same record shape the driver's own log writes, so the packages'
  # records interleave with it — the `service ready` preflight record
  # at DEBUG (ER-1), the renderer's page durations, Asciidoctor's own
  # messages at their severity, which a nil logger dropped.
  LOGGER = SysmlPublisher::Log.new(
    $stdout,
    level: VERBOSE ? Logger::DEBUG : Logger::INFO,
    formatter: SysmlPublisher::Formatters::Json
  )

  module_function

  # log is one NDJSON record, the CLI's JSON formatter's shape: the
  # level, a UTC time, the message, and the keywords' values as they
  # are (CLI-6's raw_value rule).
  def log(level, msg, **keywords)
    require "json"
    time = Time.now.utc.strftime("%Y-%m-%dT%H:%M:%SZ")
    puts JSON.generate({ level:, time:, msg: msg.to_s }.merge(keywords))
  end

  def duration(from)
    "#{((Process.clock_gettime(Process::CLOCK_MONOTONIC) - from) * 1000).round(2)}ms"
  end

  def started_at
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  # macros_files is the plugins to load this publish: every .rb under
  # the plugins directory, sorted, so the run is deterministic (the
  # walk ModelFolder reads, CLI-2). The files are re-read every
  # publish, so a change to them is picked up the way a model change
  # is — the extension's watcher watches the plugins with the model.
  def macros_files
    return [] if MACROS_DIR.empty? || !File.directory?(MACROS_DIR)

    Dir[File.join(MACROS_DIR, "**", "*.rb")].sort
  end

  # publish publishes the model once and reports it. n is the attempt
  # number: 1 is the preview's first publish, whose success may serve;
  # every later one is a republish of a served site. It answers whether
  # the publish succeeded — the extension's republish loop reads that.
  def publish(n)
    started = started_at
    macros = macros_files
    log("info", "macros loaded", files: macros.length)
    model = SysmlPublisher::ModelFolder.new(
      dir: MODEL_DIR, api: API, logger: LOGGER,
      client: SysmlPublisher::ConnectClient.new(API)
    ).load
    model.warnings.each { |w| log("warn", "model warning", diagnostic: w) }

    tree = SysmlPublisher::Tree.build(model: model)
    tree.warnings.each { |w| log("warn", w) }

    site = SysmlPublisher::Site.render(
      tree:, logger: LOGGER,
      views: SysmlPublisher::Views::InProcess.new(model:, procs: VIEWS_PROCS),
      options: SysmlPublisher::Site::Options.new(title: TITLE, base_url: BASE_URL),
      macros:
    )
    site.macro_warnings.each do |w|
      kw = { page: w.page, macro: w.macro }
      kw[:location] = w.location unless w.location.empty?
      log("warn", w.message, **kw)
    end
    site.write(SITE_DIR)

    log("info", "preview served", address: PREVIEW_URL) if n == 1 && !PREVIEW_URL.empty?
    log("info", n == 1 ? "site published" : "site republished",
        pages: tree.pages.length, landing: File.join(SITE_DIR, "index.html"),
        queries: model.stats.queries, element_reads: model.stats.reads,
        cache_hits: model.stats.hits, duration: duration(started))
    true
  rescue SysmlPublisher::DiagnosticsError => e
    e.errors.each { |d| log("error", "model error", diagnostic: d) }
    if n == 1
      log("error", "publishing failed: the model has errors; nothing written", errors: e.errors.length)
    else
      log("warn", "republishing failed: the model has errors; the published site stays (CLI-11)",
          errors: e.errors.length)
    end
    false
  rescue StandardError => e
    if n == 1
      log("error", "publishing failed; nothing written", error: e.message)
    else
      log("warn", "republishing failed; the published site stays (CLI-11)", error: e.message)
    end
    false
  ensure
    # The model is re-read on every publish, so its client closes here:
    # the service keeps the model it parsed (DS-1); this side keeps
    # nothing but the files it wrote.
    model&.close if defined?(model)
  end
end
