# frozen_string_literal: true

# Host-side poetry check: lint the app's ERB against the committed
# registry + controllers manifest.
# Loaded automatically by the engine (lib/tasks).
namespace :poetry do
  desc "Lint app ERB + icon declarations in app Ruby against the poetry registry " \
       "(a glob arg, or several, overrides the default sweep; POETRY_CHECK_JSON=1 for JSON; " \
       "POETRY_CHECK_SINCE=HEAD counts " \
       "the warnings a file already held at that revision without listing them; POETRY_CHECK_CHANGED=1 sweeps " \
       "only the files changed since)"
  task :check, [:glob] => :environment do |_task, args|
    # The linter parses ERB with herb, which stays out of poetry's runtime
    # dependencies on purpose (hosts never need it to RENDER) - same
    # optional-parser posture as poetry:verify's template gate. From
    # Rails 8.2 Action View depends on herb, so the bundle has it already.
    unless Poetry::Core::CSS::TemplateClasses.available?
      abort "poetry:check: the herb gem is required to parse templates - " \
            "`bin/rails g poetry:install` adds it to your development group " \
            "(or add `gem \"herb\"` to the Gemfile yourself and bundle)"
    end

    # One run of the sweep the command line and the MCP server also make
    # (Poetry::Core::Check::Sweep), told what a booted app knows: the
    # catalog built from the loaded classes (every published registry in
    # the boot, the app's own components and poetry_* helper methods, every
    # registered icon set - Poetry::Ui::CheckCatalog, shared with
    # poetry:audit), which compiler the app renders with, and that the
    # committed registry can be held against the live classes.
    #
    # The compile tier: Rails checks an app's views (`bin/rails herb:check`
    # walks the view paths), which leaves the templates that sit beside
    # their components unchecked - the app's own and the ones the gems
    # ship. They compile here in the same posture. A herb older than the
    # gate is written for leaves the tier out and says so, on stderr so the
    # JSON stays whole.
    compile_gap = Poetry::Core::Check::Compile.unavailable
    warn "poetry:check: #{compile_gap} - component templates were not compiled" if compile_gap
    compile = Poetry::Core::Check::Compile.new(rendering: Poetry::Core::Check::Compile.rendering?) unless compile_gap
    sweep = Poetry::Core::Check::Sweep.new(root: Rails.root, catalog: Poetry::Ui::CheckCatalog.build(root: Rails.root),
                                           compile: compile, shipped: Poetry::Core::Registry.roots, live: true,
                                           tiers: Poetry::Ui::CheckCatalog.tiers)

    # Default sweep: ERB through the template tier, app Ruby through the
    # icon-declaration tier (the FLASH_ICONS pattern lives in .rb). Several
    # paths are several arguments: poetry:check[app/views/a.erb,app/views/b.erb].
    patterns = args[:glob] ? [args[:glob], *args.extras] : nil
    paths, = sweep.expand(patterns)
    if paths.empty?
      warn "poetry check: no files matched #{(patterns || Poetry::Ui::CheckCatalog::PATTERNS).join(", ").inspect}"
      exit 0
    end

    # The run set against an earlier revision. POETRY_CHECK_SINCE names it
    # (HEAD, main, a commit): a warning a file already held there is
    # counted and not listed, so an edit is told of what it brought in.
    # Errors are always listed. POETRY_CHECK_CHANGED=1 sweeps only the
    # files changed since the revision, HEAD unless one is named, and the
    # ones git does not track yet. A value that is no revision stops the
    # run: a typo must not quietly check nothing. POETRY_CHECK_DESIGN=1
    # adds the taste tier's warnings.
    result = begin
      sweep.run(files: paths, since: ENV.fetch("POETRY_CHECK_SINCE", nil),
                changed: ENV["POETRY_CHECK_CHANGED"] == "1", design: ENV["POETRY_CHECK_DESIGN"] == "1")
    rescue ArgumentError => e
      abort "poetry:check: POETRY_CHECK_SINCE #{e.message}"
    end
    if result.files.empty?
      puts(ENV["POETRY_CHECK_JSON"] == "1" ? "[]" : "poetry check: no files changed since #{result.revision}")
      exit 0
    end
    findings = result.findings

    if ENV["POETRY_CHECK_JSON"] == "1"
      puts Poetry::Core::Check.to_json(findings)
    else
      puts Poetry::Core::Check.to_text(findings, since: result.revision)
    end

    exit 1 if findings.any? { |finding| finding.severity == :error }
  end
end
