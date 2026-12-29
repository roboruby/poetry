# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "net/http"
require "open3"
require "rubygems/package"
require "uri"

# The release mechanics for the Poetry family, driven by rake from
# tools/releaser locally and by the Release workflow. Every decision is a
# plain method the tests cover; the network and git calls are small and
# separate so nothing here needs a runner to be understood.
module Releaser
  ROOT = File.expand_path("../../..", __dir__)
  # The family, in publish order: dependencies first, the umbrella last.
  # Versions, changelog dates and release notes cover all of it.
  # poetry-figma needs only poetry-core; it follows poetry-agent, whose MCP
  # server its Figma tools join.
  GEMS = %w[poetry-core poetry-lucide poetry-tabler poetry-hugeicons poetry-phosphor poetry-heroicons
            poetry-simple_icons poetry-solar poetry-blode poetry-charts poetry-motion poetry-island poetry-extract poetry-ui
            poetry-agent poetry-figma poetry-simple_form poetry-jumpstart_pro poetry-docs poetry].freeze
  # What the release builds, signs and pushes: the family without the docs
  # engine, which a host takes from this repository at the tag instead.
  PUBLISHED = (GEMS - %w[poetry-docs]).freeze
  # The package.json trees the family versions in lockstep. The Figma
  # plugin's is private and nothing reads its version; it moves with the
  # gem that ships the plugin, so the two never disagree.
  PACKAGES = %w[gems/poetry-core gems/poetry-charts gems/poetry-motion gems/poetry-island gems/poetry-agent
                gems/poetry-figma/plugin].freeze
  # What the umbrella gem may ship, and nothing else.
  UMBRELLA_DOCS = %w[README.md CHANGELOG.md LICENSE.txt].freeze
  ISSUER = "https://token.actions.githubusercontent.com"
  NO_CHANGES = "- Version bump with the family; no changes in this gem."

  class Error < StandardError; end

  def self.version(root = ROOT) = File.read(File.join(root, "VERSION")).strip
  def self.gem_dir(name, root = ROOT) = name == "poetry" ? root : File.join(root, "gems", name)
  def self.gem_file(name, version) = "#{name}-#{version}.gem"

  # VERSION into every version.rb and package.json. A package that imports
  # another of the family names it as a peer at exactly the family's
  # version, as the gemspecs do: the two are released together, and a
  # module new in one is not in the other's last release.
  module Versions
    # A family package's peer range in a package.json, one a line. The dev
    # dependency on the same package is the folder beside it (file:) and
    # has no version to stamp.
    PEER = %r{^(\s*"@poetry/[^"]+":\s*")(?!file:)[^"]+(")}

    def self.version_file(root, name)
      Dir.glob(File.join(Releaser.gem_dir(name, root), "lib/**/version.rb")).min_by(&:length) or
        raise Error, "no version.rb under #{Releaser.gem_dir(name, root)}"
    end

    # Rewrites every file to the version; returns the paths that changed.
    def self.stamp(root, version)
      changed = []
      GEMS.each do |name|
        path = version_file(root, name)
        text = File.read(path)
        raise Error, "no VERSION constant in #{path}" unless text.match?(/VERSION = "[^"]+"/)

        updated = text.sub(/VERSION = "[^"]+"/, "VERSION = \"#{version}\"")
        next if updated == text

        File.write(path, updated)
        changed << path
      end
      PACKAGES.each do |dir|
        path = File.join(root, dir, "package.json")
        text = File.read(path)
        updated = text.sub(/^(\s*"version":\s*")[^"]+(")/) { "#{Regexp.last_match(1)}#{version}#{Regexp.last_match(2)}" }
                      .gsub(PEER) { "#{Regexp.last_match(1)}#{version}#{Regexp.last_match(2)}" }
        unless updated == text
          File.write(path, updated)
          changed << path
        end
        lock = File.join(root, dir, "package-lock.json")
        changed << lock if File.exist?(lock) && stamp_lock(lock, version)
      end
      changed
    end

    # npm's lock names the package's version twice (the root and the ""
    # package), its peers' ranges once more, and the version of a family
    # package it links to; npm writes it as JSON.stringify(obj, null, 2),
    # which a Ruby round trip reproduces byte for byte.
    def self.stamp_lock(path, version)
      lock = JSON.parse(File.read(path))
      return false if lock_versions(lock).uniq == [version]

      lock["version"] = version
      own = lock.dig("packages", "")
      own["version"] = version if own
      family_peers(own).each_key { |name| own["peerDependencies"][name] = version }
      linked(lock).each { |package| package["version"] = version }
      File.write(path, "#{JSON.pretty_generate(lock)}\n")
      true
    end

    # Every place a parsed lock says the family's version.
    def self.lock_versions(lock)
      own = lock.dig("packages", "")
      [lock["version"], own&.fetch("version", nil), *family_peers(own).values, *linked(lock).map { |package| package["version"] }]
    end

    # The peers of a parsed package.json, or of a lock's own entry, that are
    # packages of the family: name => range.
    def self.family_peers(package)
      (package || {}).fetch("peerDependencies", {}).select { |name, _| name.start_with?("@poetry/") }
    end

    # The family packages a parsed lock links to by their folder.
    def self.linked(lock)
      lock.fetch("packages", {}).select { |folder, _| folder.start_with?("../") }.values
          .select { |package| package["name"].to_s.start_with?("@poetry/") }
    end

    # Every file that disagrees with the version, as "path: found".
    def self.mismatches(root, version)
      out = []
      GEMS.each do |name|
        path = version_file(root, name)
        found = File.read(path)[/VERSION = "([^"]+)"/, 1]
        out << "#{path}: #{found.inspect}" unless found == version
      end
      PACKAGES.each do |dir|
        path = File.join(root, dir, "package.json")
        package = JSON.parse(File.read(path))
        [package["version"], *family_peers(package).values].each do |found|
          out << "#{path}: #{found.inspect}" unless found == version
        end
        lock = File.join(root, dir, "package-lock.json")
        next unless File.exist?(lock)

        lock_versions(JSON.parse(File.read(lock))).each do |found_in_lock|
          out << "#{lock}: #{found_in_lock.inspect}" unless found_in_lock == version
        end
      end
      out
    end
  end

  # Keep a Changelog files, one per gem: "## [X]" heads the work in progress
  # and gains its date at release.
  module Changelog
    def self.undated(version) = /^## \[#{Regexp.escape(version)}\]$/
    def self.dated(version) = /^## \[#{Regexp.escape(version)}\] - \d{4}-\d{2}-\d{2}$/
    def self.any(version) = /^## \[#{Regexp.escape(version)}\](?: - \d{4}-\d{2}-\d{2})?$/

    # Dates the version's heading, or inserts a no-changes section when the
    # gem has none. Returns :dated, :inserted or :unchanged.
    def self.date(path, version, date)
      text = File.read(path)
      return :unchanged if text.match?(dated(version))

      if text.match?(undated(version))
        File.write(path, text.sub(undated(version), "## [#{version}] - #{date}"))
        :dated
      else
        section = "## [#{version}] - #{date}\n\n### Changed\n\n#{NO_CHANGES}\n\n"
        updated = text.sub(/^## \[/) { "#{section}## [" }
        updated = "#{text.rstrip}\n\n#{section.rstrip}\n" if updated == text
        File.write(path, updated)
        :inserted
      end
    end

    # The body of the version's section without its heading, or nil.
    def self.section(path, version)
      lines = File.read(path).lines
      start = lines.index { |l| l.match?(any(version)) } or return nil
      rest = lines[(start + 1)..]
      stop = rest.index { |l| l.start_with?("## [") } || rest.size
      rest[0...stop].join.strip
    end
  end

  # The GitHub release notes: every gem's section for the version.
  module Notes
    # The longest body GitHub takes for a release.
    LIMIT = 125_000

    def self.assemble(root, version)
      parts = GEMS.map do |name|
        body = Changelog.section(File.join(Releaser.gem_dir(name, root), "CHANGELOG.md"), version) || NO_CHANGES
        "## #{name}\n\n#{body}"
      end
      "# Poetry #{version}\n\n#{parts.join("\n\n")}\n"
    end

    # The draft release's body: the assembled notes while GitHub takes them;
    # past its limit, a line a gem linking that gem's section in its changelog
    # at the tag, its entries counted under each heading, and the assembled
    # notes go up with the release as a file. `source` is the repository's URL.
    def self.body(root, version, source:, limit: LIMIT)
      notes = assemble(root, version)
      return notes if notes.length <= limit

      lines = GEMS.map do |name|
        changelog = name == "poetry" ? "CHANGELOG.md" : "gems/#{name}/CHANGELOG.md"
        text = File.read(File.join(root, changelog))
        heading = text[Changelog.any(version)]
        link = "#{source}/blob/#{Tag.name(version)}/#{changelog}#{"##{anchor(heading)}" if heading}"
        "- [#{name}](#{link}): #{tally(Changelog.section(File.join(root, changelog), version))}"
      end
      "# Poetry #{version}\n\nThe notes for every gem run past what a GitHub release holds, so they are attached as " \
        "notes-#{version}.md, and each gem's are in its changelog at the tag.\n\n#{lines.join("\n")}\n"
    end

    # GitHub's anchor for a changelog heading: "## [0.2.0] - 2026-12-15" is #020---2026-12-15.
    def self.anchor(heading) = heading.delete_prefix("## ").downcase.gsub(/[^a-z0-9 _-]/, "").tr(" ", "-")

    # "Added 3, Fixed 2": the entries under each heading of a section, counted;
    # entries under no heading are counted as entries.
    def self.tally(section)
      return "no changes" if section.nil? || section.lines.grep(/\A- /).map(&:chomp) == [NO_CHANGES]

      counts = Hash.new(0)
      kind = nil
      section.each_line do |line|
        if line.start_with?("### ")
          kind = line.delete_prefix("### ").strip
        elsif line.start_with?("- ")
          counts[kind] += 1
        end
      end
      counts.map { |heading, count| heading ? "#{heading} #{count}" : "#{count} entries" }.join(", ")
    end
  end

  # gem build for every published gem, reproducible: SOURCE_DATE_EPOCH is the commit
  # time of the ref under release, so a rebuild is byte-identical.
  module Build
    def self.epoch(root, ref = "HEAD")
      out = IO.popen(["git", "-C", root, "log", "-1", "--format=%ct", ref], &:read).to_s.strip
      raise Error, "no commit time for #{ref}" unless out.match?(/\A\d+\z/)

      out.to_i
    end

    def self.build(root, name, version, out_dir, epoch:)
      out = File.join(out_dir, Releaser.gem_file(name, version))
      ok = system({ "SOURCE_DATE_EPOCH" => epoch.to_s }, "gem", "build", "#{name}.gemspec", "--output", out,
                  chdir: Releaser.gem_dir(name, root), out: File::NULL)
      raise Error, "gem build failed for #{name}" unless ok

      out
    end

    # Minifies first, so each gem with JavaScript ships its dist/ tree, and
    # builds the Figma plugin; checks every built gem carries a minified twin
    # of each source file and poetry-figma carries its plugin, and always
    # removes dist/ again so the repository keeps serving source.
    def self.all(root, version, out_dir, epoch:)
      FileUtils.mkdir_p(out_dir)
      Minify.gems(root).each { |name| Minify.run(root, name) }
      Plugin.run(root)
      files = PUBLISHED.map { |name| build(root, name, version, out_dir, epoch: epoch) }
      Minify.gems(root).each do |name|
        packed = Gem::Package.new(File.join(out_dir, Releaser.gem_file(name, version))).spec.files
        missing = Minify.missing(root, name, packed)
        raise Error, "#{name} would ship without minified #{missing.join(', ')}" unless missing.empty?
      end
      packed = Gem::Package.new(File.join(out_dir, Releaser.gem_file(Plugin::GEM, version))).spec.files
      missing = Plugin.missing(packed)
      raise Error, "#{Plugin::GEM} would ship without its plugin's #{missing.join(', ')}" unless missing.empty?

      files
    ensure
      Minify.clean(root)
    end

    def self.checksums(files) = files.to_h { |f| [File.basename(f), Digest::SHA256.file(f).hexdigest] }

    def self.umbrella_files(root)
      spec = Gem::Specification.load(File.join(root, "poetry.gemspec"))
      raise Error, "poetry.gemspec did not load" unless spec

      spec.files
    end

    # The umbrella ships lib/ and the three root documents, nothing below the root.
    def self.check_umbrella!(root)
      strays = umbrella_files(root).reject { |f| f.start_with?("lib/") || UMBRELLA_DOCS.include?(f) }
      raise Error, "the umbrella gem would ship #{strays.join(', ')}" unless strays.empty?

      true
    end
  end

  # The minified JavaScript a released gem serves. tools/minifier (esbuild,
  # pinned) turns a gem's app/javascript into dist/javascript file for file,
  # with a source map beside each; the gemspec adds dist/ to the gem and
  # Poetry::Core.javascript_path makes the engine serve it.
  module Minify
    MINIFIER = File.join("tools", "minifier")

    # The published gems with an importmap JavaScript tree.
    def self.gems(root)
      PUBLISHED.select { |name| Dir.glob(File.join(Releaser.gem_dir(name, root), "app/javascript/**/*.js")).any? }
    end

    def self.dist(root, name) = File.join(Releaser.gem_dir(name, root), "dist")

    def self.run(root, name)
      minifier = File.join(root, MINIFIER)
      unless File.directory?(File.join(minifier, "node_modules", "esbuild"))
        raise Error, "#{MINIFIER} has no esbuild; run `npm ci` there first"
      end

      gem_dir = Releaser.gem_dir(name, root)
      ok = system("node", File.join(minifier, "minify.mjs"), File.join(gem_dir, "app/javascript"),
                  File.join(gem_dir, "dist/javascript"))
      raise Error, "minifying failed for #{name}" unless ok

      dist(root, name)
    end

    def self.clean(root) = gems(root).each { |name| FileUtils.rm_rf(dist(root, name)) }

    # Source files whose minified twin is not among a gem's packed files.
    def self.missing(root, name, packed)
      source = File.join(Releaser.gem_dir(name, root), "app/javascript")
      expected = Dir.glob("**/*.js", base: source).map { |path| "dist/javascript/#{path}" }
      expected - packed
    end
  end

  # The Figma plugin poetry-figma ships built. Its plugin/dist is ignored by
  # git; the gemspec packs whatever is there, so each build writes it again
  # from nothing with the plugin's own esbuild, pinned by its lockfile
  # (`npm ci --ignore-scripts` in the plugin first). The tree is left built:
  # it is what a developer imports into Figma, and the repository serves
  # nothing from it.
  module Plugin
    GEM = "poetry-figma"
    DIR = File.join("gems", GEM, "plugin")
    # What the gem needs of the build: the manifest's main and ui, and the
    # applier and reader the executable sends as code.
    OUTPUTS = %w[code.js ui.html applier.js reader.js].freeze

    def self.dist(root) = File.join(root, DIR, "dist")

    def self.run(root)
      dir = File.join(root, DIR)
      unless File.directory?(File.join(dir, "node_modules", "esbuild"))
        raise Error, "#{DIR} has no esbuild; run `npm ci --ignore-scripts` there first"
      end

      FileUtils.rm_rf(dist(root))
      raise Error, "building the Figma plugin failed" unless system("node", "build.mjs", chdir: dir)

      dist(root)
    end

    # The outputs that are not among the gem's packed files.
    def self.missing(packed) = OUTPUTS.map { |file| "plugin/dist/#{file}" } - packed
  end

  # sigstore bundles, signed with the workflow's OIDC identity and verified
  # against it before anything is pushed.
  module Sign
    def self.bundle_for(gem_path) = "#{gem_path}.sigstore.json"

    def self.identity(repository:, ref:, workflow: ".github/workflows/release.yml")
      "https://github.com/#{repository}/#{workflow}@#{ref}"
    end

    def self.sign(gem_path)
      ok = system("sigstore-cli", "sign", gem_path, "--bundle", bundle_for(gem_path))
      raise Error, "signing failed for #{File.basename(gem_path)}" unless ok

      bundle_for(gem_path)
    end

    def self.verify(gem_path, identity:, issuer: ISSUER)
      ok = system("sigstore-cli", "verify", "--bundle", bundle_for(gem_path), "--certificate-identity", identity,
                  "--certificate-oidc-issuer", issuer, gem_path)
      raise Error, "verification failed for #{File.basename(gem_path)}" unless ok

      true
    end
  end

  # Idempotent pushes: a version RubyGems already holds is skipped when the
  # checksum matches and stops the release when it does not.
  module Push
    def self.decision(remote_sha, local_sha)
      return :push if remote_sha.nil?

      remote_sha == local_sha ? :skip : :abort
    end

    # The CDN in front of the API caches a not-found for a minute, so the
    # lookup carries a fresh query string every time.
    def self.remote_sha(name, version)
      uri = URI("https://rubygems.org/api/v2/rubygems/#{name}/versions/#{version}.json?fresh=#{Time.now.to_f}")
      response = Net::HTTP.get_response(uri)
      case response
      when Net::HTTPNotFound then nil
      when Net::HTTPSuccess then JSON.parse(response.body)["sha"]
      else raise Error, "RubyGems answered #{response.code} for #{name} #{version}"
      end
    end

    REPUSH_REFUSED = /Repushing of gem versions is not allowed/

    # Pushes, and returns :pushed; when RubyGems refuses a repush the version
    # is already there, so the checksum is fetched again (the API may lag)
    # and a match is :skip while a mismatch stops the release.
    def self.push(gem_path, attestation:, name: nil, version: nil, local_sha: nil, fetch: nil)
      output, status = Open3.capture2e("gem", "push", gem_path, "--attestation", attestation)
      $stdout.print output
      return :pushed if status.success?
      raise Error, "push failed for #{File.basename(gem_path)}" unless output.match?(REPUSH_REFUSED) && fetch

      settle(name, version, local_sha, fetch: fetch)
    end

    # After a refused repush: the checksum RubyGems holds, asked for again a
    # few times because the API can lag the push by a minute.
    def self.settle(name, version, local_sha, fetch:, attempts: 6, pause: 10)
      remote = nil
      attempts.times do
        remote = fetch.call
        break if remote

        sleep pause
      end
      raise Error, "#{name} #{version} refused as a repush but never appears in the API" if remote.nil?
      raise Error, "#{name} #{version} is on RubyGems with a different checksum; stop and look" unless remote == local_sha

      :skip
    end

    def self.all(root, version, out_dir, log: $stdout)
      PUBLISHED.each do |name|
        gem_path = File.join(out_dir, Releaser.gem_file(name, version))
        local_sha = Digest::SHA256.file(gem_path).hexdigest
        case decision(remote_sha(name, version), local_sha)
        when :push
          log.puts "push #{name} #{version}"
          outcome = push(gem_path, attestation: Sign.bundle_for(gem_path), name: name, version: version,
                         local_sha: local_sha, fetch: -> { remote_sha(name, version) })
          log.puts "skip #{name} #{version}: RubyGems already held it with this checksum" if outcome == :skip
        when :skip
          log.puts "skip #{name} #{version}: already on RubyGems with this checksum"
        when :abort
          raise Error, "#{name} #{version} is on RubyGems with a different checksum; stop and look"
        end
      end
      root
    end

    def self.await(version)
      ok = system("rubygems-await", *PUBLISHED.map { |name| "#{name}:#{version}" })
      raise Error, "rubygems-await failed" unless ok

      true
    end
  end

  # The annotated tag and the draft release the train creates; the tag check
  # the workflow repeats before it builds anything.
  module Tag
    def self.name(version) = "v#{version}"

    def self.verify(root, ref, version, main: "origin/main")
      raise Error, "#{ref.inspect} is not the tag for VERSION #{version} (expected #{name(version)})" unless ref == name(version)

      mismatches = Versions.mismatches(root, version)
      raise Error, "version files disagree with VERSION:\n  #{mismatches.join("\n  ")}" unless mismatches.empty?
      raise Error, "#{ref} is not an ancestor of #{main}" unless system("git", "-C", root, "merge-base", "--is-ancestor", ref, main)

      true
    end

    def self.create(root, version)
      tag = name(version)
      exists = system("git", "-C", root, "rev-parse", "-q", "--verify", "refs/tags/#{tag}", out: File::NULL, err: File::NULL)
      raise Error, "#{tag} already exists" if exists

      system("git", "-C", root, "tag", "-a", tag, "-m", "Version #{version}", exception: true)
      system("git", "-C", root, "push", "origin", tag, exception: true)
      tag
    end

    def self.draft_release(root, version, notes_path, attachments: [])
      system("gh", "release", "create", name(version), "--draft", "--verify-tag", "--title", "Poetry #{version}",
             "--notes-file", notes_path, *attachments, chdir: root, exception: true)
      true
    end
  end
end
