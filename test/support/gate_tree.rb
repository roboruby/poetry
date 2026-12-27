# frozen_string_literal: true

require "fileutils"
require "open3"
require "tmpdir"

# A small family in a repository of its own, for the tests of bin/gate:
# poetry-core, poetry-ui whose gemspec depends on it, poetry-docs whose
# Gemfile names both, a package in poetry-core, and the root. The names are
# the family's own where a rule of the gate reads one (Family::READS).
module GateTree
  CI = <<~YAML
    jobs:
      javascript:
        strategy:
          matrix:
            gem:
              - { name: poetry-core, dir: gems/poetry-core }
  YAML
  FILES = {
    ".github/workflows/ci.yml" => CI, ".gitignore" => "tmp/\nGemfile.lock\n",
    "Rakefile" => "task :default\n", "lib/poetry.rb" => "module Poetry; end\n", "CHANGELOG.md" => "# Changelog\n",
    "gems/poetry-core/Rakefile" => "task :default\n", "gems/poetry-core/lib/core.rb" => "CORE = 1\n",
    "gems/poetry-core/poetry-core.gemspec" => "Gem::Specification.new { |spec| spec.name = \"poetry-core\" }\n",
    "gems/poetry-core/package.json" => "{}\n",
    "gems/poetry-ui/Rakefile" => "task :default\n", "gems/poetry-ui/lib/ui.rb" => "UI = 1\n",
    "gems/poetry-ui/poetry-ui.gemspec" => "spec.add_dependency \"poetry-core\", \"= 1\"\n",
    "gems/poetry-docs/Rakefile" => "task :default\n", "gems/poetry-docs/app/docs.rb" => "DOCS = 1\n",
    "gems/poetry-docs/Gemfile" => "gemspec\ngem \"poetry-ui\", **sibling.call(\"poetry-ui\")\n"
  }.freeze

  private

  # A repository holding the small family, committed, for the block.
  #
  # @yieldparam root [String]
  def in_tree
    Dir.mktmpdir do |dir|
      root = File.realpath(dir)
      FILES.each { |path, text| write(root, path, text) }
      git(root, "init", "--quiet", "--initial-branch", "main")
      # Git looks after a repository in the background once it is committed to,
      # and the folder is removed when the test ends.
      git(root, "config", "maintenance.auto", "false")
      commit(root, "the family")
      yield root
    end
  end

  def write(root, path, text)
    FileUtils.mkdir_p(File.dirname(File.join(root, path)))
    File.write(File.join(root, path), text)
  end

  # @return [String] the commit
  def commit(root, message)
    git(root, "add", "--all")
    git(root, "-c", "user.name=Gate", "-c", "user.email=gate@example.com", "commit", "--quiet", "--message", message)
    git(root, "rev-parse", "HEAD").strip
  end

  def git(root, *)
    out, status = Open3.capture2e("git", "-C", root, *)
    raise out unless status.success?

    out
  end

  # Runs the block with the variables set, nil taking one away, and puts
  # the environment back after.
  def with_env(variables)
    before = variables.to_h { |name, _| [name, ENV.fetch(name, nil)] }
    variables.each { |name, value| value ? ENV.store(name, value) : ENV.delete(name) }
    yield
  ensure
    before.each { |name, value| value ? ENV.store(name, value) : ENV.delete(name) }
  end
end
