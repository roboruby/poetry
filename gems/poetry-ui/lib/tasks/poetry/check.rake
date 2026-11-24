# frozen_string_literal: true

# Host-side poetry check: lint the app's ERB against the committed
# registry + controllers manifest.
# Loaded automatically by the engine (lib/tasks).
namespace :poetry do
  desc "Lint app ERB + icon declarations in app Ruby against the poetry registry " \
       "(glob arg overrides the default sweep; POETRY_CHECK_JSON=1 for JSON; POETRY_CHECK_SINCE=HEAD counts " \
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

    # Default sweep: ERB through the template tier, app Ruby through the
    # icon-declaration tier (the FLASH_ICONS pattern lives in .rb).
    patterns = args[:glob] ? [args[:glob]] : Poetry::Ui::CheckCatalog::PATTERNS
    paths = patterns.flat_map { |pattern| Dir.glob(Rails.root.join(pattern).to_s) }.uniq
    if paths.empty?
      warn "poetry check: no files matched #{patterns.join(", ").inspect}"
      exit 0
    end

    # The run set against an earlier revision. POETRY_CHECK_SINCE names it
    # (HEAD, main, a commit): a warning a file already held there is
    # counted and not listed, so an edit is told of what it brought in.
    # Errors are always listed. POETRY_CHECK_CHANGED=1 sweeps only the
    # files changed since the revision, HEAD unless one is named, and the
    # ones git does not track yet. A value that is no revision stops the
    # run: a typo must not quietly check nothing.
    revision = ENV["POETRY_CHECK_SINCE"].to_s.strip
    changed_only = ENV["POETRY_CHECK_CHANGED"] == "1"
    since = begin
      if changed_only || !revision.empty?
        Poetry::Core::Check::Since.new(root: Rails.root, revision: revision.empty? ? "HEAD" : revision)
      end
    rescue ArgumentError => e
      abort "poetry:check: POETRY_CHECK_SINCE #{e.message}"
    end
    paths = since.changed(paths) if changed_only
    if paths.empty?
      puts(ENV["POETRY_CHECK_JSON"] == "1" ? "[]" : "poetry check: no files changed since #{since.revision}")
      exit 0
    end

    # Every published registry in the boot (poetry-ui, poetry-charts, any
    # engine on the DSL that committed one, the app's own file): no gem is
    # named, and the app's own components and poetry_* helper methods join
    # the valid set with contracts of their own. One builder, shared with
    # poetry:audit (Poetry::Ui::CheckCatalog).
    roots = Poetry::Core::Registry.roots
    catalog = Poetry::Ui::CheckCatalog.build(root: Rails.root)
    # The compile tier: Rails checks an app's views (`bin/rails
    # herb:check` walks the view paths), which leaves the templates that
    # sit beside their components unchecked - the app's own and the ones
    # the gems ship. They compile here in the same posture. A herb older
    # than the gate is written for leaves the tier out and says so, on
    # stderr so the JSON stays whole.
    compile_gap = Poetry::Core::Check::Compile.unavailable
    warn "poetry:check: #{compile_gap} - component templates were not compiled" if compile_gap
    rendering = Poetry::Core::Check::Compile.rendering?
    compile = Poetry::Core::Check::Compile.new(rendering: rendering) unless compile_gap
    # The renderable rule rides with the runner: a component class that
    # declares an option, a style or a slot named `format` defines the
    # reader Rails asks a component for. A render from a controller asks,
    # on every Rails, and a render in a view does not, so the finding is
    # a warning whatever the Rails.
    # What the sweep finds in a set of files read from a root: the
    # mechanical findings and, on request, the taste tier's (design-slop
    # warnings in the same vocabulary). One reader for the files as they
    # are and for the files as an earlier revision had them. DesignLint
    # herb-parses templates - the .rb paths in the sweep are the
    # declaration tier's, not its; mailer templates are not pages (no
    # stylesheet, no tokens) and skip the taste tier too.
    runner = Poetry::Core::Check::Runner.new(catalog, compile: compile)
    sweep = lambda do |files, root|
      found = runner.run(files, root: root)
      next found unless ENV["POETRY_CHECK_DESIGN"] == "1"

      found + files.grep(/\.erb\z/).reject { |file| Poetry::Core::Check.mail_template?(file, root: root) }
                   .flat_map { |file| Poetry::Core::DesignLint.lint(File.read(file), file: file) }
    end
    findings = sweep.call(paths, Rails.root)
    unless revision.empty?
      since.earlier(paths) do |earlier_root, files|
        since.mark(findings, sweep.call(files, earlier_root), earlier_root: earlier_root)
      end
    end
    findings += compile.scan(roots.reject { |root| root.to_s == Rails.root.to_s }) if compile

    # The taste tier's nudge about the stock theme fires only for a
    # FOREIGN DESIGN.md (a brand waiting to be applied) - poetry's own
    # export IS the current state.
    if ENV["POETRY_CHECK_DESIGN"] == "1"
      design_md = Rails.root.join("DESIGN.md")
      foreign = design_md.exist? && Poetry::Core::DesignMd.parse(design_md.read)["theme"].nil?
      findings += Poetry::Core::DesignLint.lint_dom(
        doc: nil,
        context: { design_md_present: foreign,
                   overrides_present: Rails.root.join("app/assets/tailwind/poetry/design-overrides.css").exist? }
      )
    end

    # The shared-name tier: every poetry token name or theme key the app's
    # own stylesheets declare. Poetry's values are defaults, so the host's
    # win inside poetry's components too - a warning that says which, and
    # what the role paints, so a name that means something else here is a
    # decision and not a surprise. The installer prints the same report.
    findings += Poetry::Core::CSS::TokenCollisions.scan(root: Rails.root).collisions.map do |collision|
      Poetry::Core::Check::Finding.new(rule: "token-collision", severity: :warning,
                                       message: "#{collision.name} is yours, so it wins inside poetry's " \
                                                "components too - poetry uses it for #{collision.role}",
                                       file: collision.path, line: collision.line)
    end

    # The committed app registry (poetry:registry) against the live
    # classes: stale means the MCP server describes components the app no
    # longer has, or misses new ones. Missing is not a finding (opt-in).
    if Poetry::Core::Registry.invalid_at?(Rails.root)
      findings << Poetry::Core::Check::Finding.new(
        rule: "registry-invalid", severity: :warning, file: Poetry::Core::Registry::RELATIVE_PATH,
        message: "the committed app registry is not a registry file (empty, malformed, or the wrong shape) - " \
                 "run `bin/rails poetry:registry` to rewrite it; until then the boot-free surfaces ignore it"
      )
    elsif Poetry::Core::HostComponents.committed_state(root: Rails.root) == :stale
      findings << Poetry::Core::Check::Finding.new(
        rule: "registry-stale", severity: :warning, file: Poetry::Core::Registry::RELATIVE_PATH,
        message: "the committed app registry no longer matches app/components - run " \
                 "`bin/rails poetry:registry` and commit (poetry:verify fails on this)"
      )
    end

    # A Tailwind entry with neither preflight nor poetry's reset floor:
    # the components lose the normalizations they lean on (measured
    # against the golden corpus). One line, like the installer's.
    entry = Rails.root.join("app/assets/tailwind/application.css")
    if entry.exist? && Poetry::Ui::ResetFloor.entry_state(entry.read) == :none
      findings << Poetry::Core::Check::Finding.new(
        rule: "preflight-missing", severity: :warning, file: "app/assets/tailwind/application.css",
        message: "the Tailwind entry imports neither preflight nor poetry's reset floor - run " \
                 "`bin/rails g poetry:install --no-preflight` to vendor the floor (the components lean on " \
                 "preflight's normalizations)"
      )
    end

    # The app's controllers manifest (poetry:stimulus:manifest) against
    # the sources: stale means validation runs against controllers the
    # app no longer has. Missing is not a finding (opt-in).
    if Poetry::Core::Stimulus::HostManifest.state(root: Rails.root) == :stale
      findings << Poetry::Core::Check::Finding.new(
        rule: "manifest-stale", severity: :warning, file: Poetry::Core::Stimulus::HostManifest::RELATIVE_PATH,
        message: "the app's controllers manifest no longer matches app/javascript/controllers - run " \
                 "`bin/rails poetry:stimulus:manifest` and commit (poetry:verify fails on this)"
      )
    end

    if ENV["POETRY_CHECK_JSON"] == "1"
      puts Poetry::Core::Check.to_json(findings)
    else
      puts Poetry::Core::Check.to_text(findings, since: since&.revision)
    end

    exit 1 if findings.any? { |finding| finding.severity == :error }
  end
end
