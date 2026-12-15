# frozen_string_literal: true

require_relative "lib/poetry/figma/version"

Gem::Specification.new do |spec|
  spec.name = "poetry-figma"
  spec.version = Poetry::Figma::VERSION
  spec.authors = ["Matt Solt"]
  spec.email = ["mattsolt@gmail.com"]

  spec.summary = "Poetry in Figma, both ways: a Figma library built from the components, and designs back as ERB."
  spec.description = "The Figma gem for Poetry. bin/poetry figma renders an app's components through its own " \
                     "theme in headless Chrome and builds them in Figma as component sets bound to variables " \
                     "named after Poetry's tokens; a designer's edits come back as token edits, override rules " \
                     "and poetry_* ERB. Ships the Figma plugin, the local bridge it talks to, and Figma tools for " \
                     "poetry-agent's MCP server."
  spec.homepage = "https://poetryui.com"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.4.0"
  spec.metadata["homepage_uri"] = "https://poetryui.com"
  spec.metadata["documentation_uri"] = "https://poetryui.com/figma"
  spec.metadata["source_code_uri"] = "https://github.com/roboruby/poetry/tree/main/gems/poetry-figma"
  spec.metadata["changelog_uri"] = "https://github.com/roboruby/poetry/blob/main/gems/poetry-figma/CHANGELOG.md"
  spec.metadata["bug_tracker_uri"] = "https://github.com/roboruby/poetry/issues"
  spec.metadata["rubygems_mfa_required"] = "true"

  gemspec = File.basename(__FILE__)
  # script/library/ and script/screens/ ship: `bin/poetry figma push` and `capture` run them inside the app.
  # script/spike/ is the gem's own development rig. Of the plugin, only the manifest and the built dist/ ship:
  # its sources and build tools stay here.
  dev_only_dirs = %w[bin/ test/ script/spike/ tmp/ plugin/node_modules/ plugin/src/ plugin/test/]
  dev_only_paths = %w[plugin/build.mjs plugin/package.json plugin/package-lock.json plugin/tsconfig.json]
  dev_only_files = %w[Gemfile Gemfile.lock Rakefile AGENTS.md .gitignore .rubocop.yml]
  tracked = begin
    IO.popen(%w[git ls-files -z], chdir: __dir__, err: IO::NULL) { |ls| ls.readlines("\x0", chomp: true) }
  rescue SystemCallError
    []
  end
  spec.files = tracked.reject do |f|
    (f == gemspec) || f.start_with?(*dev_only_dirs) || dev_only_paths.include?(f) ||
      dev_only_files.include?(File.basename(f))
  end
  # The built plugin (npm run build; ignored by git): the applier a push sends, the reader and the panel.
  spec.files += Dir.chdir(__dir__) { Dir["plugin/dist/*"] }.sort
  spec.bindir = "exe"
  spec.executables = ["poetry-figma"]
  spec.require_paths = ["lib"]

  spec.add_dependency "poetry-core", "= #{Poetry::Figma::VERSION}"
end
