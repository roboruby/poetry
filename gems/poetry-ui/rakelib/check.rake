# frozen_string_literal: true

# poetry check: lint consumer/agent-written ERB against the committed
# registry + controllers manifest. The mechanical, self-correctable gate an
# agent runs before its work is reviewed.
#
#   bundle exec rake poetry:check[app/views/**/*.html.erb]
#   POETRY_CHECK_JSON=1 bundle exec rake poetry:check[path]   # editor/CI output

# The catalog an installed app's `bin/rails poetry:check` builds (one
# builder, Poetry::Ui::CheckCatalog): every registry in the boot, the icon
# sets with their renames and the lookup behind an unknown name's advice.
# This task is what the eval's fixture hosts run as bin/check and from the
# check hook, so it must say what an install's task says. It once built a
# slimmer catalog of its own, and an agent in the eval was told only that
# an icon "is not in the icon set", where an installed app also names what
# to use instead.
def poetry_check_catalog
  Poetry::Ui::CheckCatalog.build(root: Rails.root)
end

# The compile tier an installed app's task runs, or nil where herb is
# older than the tier is written for.
def poetry_check_compile
  return if Poetry::Core::Check::Compile.unavailable

  Poetry::Core::Check::Compile.new(rendering: Poetry::Core::Check::Compile.rendering?)
end

namespace :poetry do
  desc "Lint consumer ERB against the poetry registry (a glob arg, or several; POETRY_CHECK_JSON=1 for JSON)"
  task :check, [:glob] do |_task, args|
    poetry_ui_boot!

    globs = [args[:glob] || "app/**/*.html.erb", *args.extras]
    paths = globs.flat_map { |glob| Dir.glob(glob) }.uniq
    if paths.empty?
      # Tripwire floor: an empty glob means the path is wrong (or the boot
      # is broken), and a linter that scanned nothing must not pass green.
      abort "poetry check: no files matched #{globs.join(", ").inspect} - check the glob/path"
    end

    findings = Poetry::Core::Check::Runner.new(poetry_check_catalog, compile: poetry_check_compile).run(paths)
    # The taste tier: design-slop warnings on request.
    if ENV["POETRY_CHECK_DESIGN"] == "1"
      findings += paths.flat_map { |path| Poetry::Core::DesignLint.lint(File.read(path), file: path) }
    end

    if ENV["POETRY_CHECK_JSON"] == "1"
      puts Poetry::Core::Check.to_json(findings)
    else
      puts Poetry::Core::Check.to_text(findings)
    end

    # Non-zero exit on any error-severity finding (CI-friendly).
    exit 1 if findings.any? { |finding| finding.severity == :error }
  end
end
