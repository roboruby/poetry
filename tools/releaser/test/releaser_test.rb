# frozen_string_literal: true

require "test_helper"

class VersionsTest < Minitest::Test
  include TreeHelper

  def test_stamp_rewrites_every_version_file_and_package_once
    root = build_tree(version: "0.1.5")
    changed = Releaser::Versions.stamp(root, "0.1.6")
    assert_equal Releaser::GEMS.size + (Releaser::PACKAGES.size * 2), changed.size
    assert_empty Releaser::Versions.mismatches(root, "0.1.6")
    assert_empty Releaser::Versions.stamp(root, "0.1.6"), "a second stamp changes nothing"
  end

  def test_mismatches_name_every_file_that_disagrees
    root = build_tree(version: "0.1.5")
    out = Releaser::Versions.mismatches(root, "0.1.6")
    assert_equal Releaser::GEMS.size + (Releaser::PACKAGES.size * 3), out.size, "version.rb, package.json and two lock fields"
    assert out.all? { |line| line.end_with?(": \"0.1.5\"") }, out.inspect
  end

  def test_package_json_keeps_its_formatting
    root = build_tree(version: "0.1.5")
    Releaser::Versions.stamp(root, "0.1.6")
    text = File.read(File.join(root, Releaser::PACKAGES.first, "package.json"))
    assert_includes text, "  \"version\": \"0.1.6\",\n"
    assert_includes text, "  \"private\": true\n"
  end
end

class ChangelogTest < Minitest::Test
  include TreeHelper

  def test_dates_the_undated_heading
    root = build_tree
    path = File.join(root, "gems/poetry-core/CHANGELOG.md")
    assert_equal :dated, Releaser::Changelog.date(path, "0.1.5", "2026-09-19")
    assert_includes File.read(path), "## [0.1.5] - 2026-09-19\n"
    assert_equal :unchanged, Releaser::Changelog.date(path, "0.1.5", "2026-09-20")
    assert_includes File.read(path), "## [0.1.5] - 2026-09-19\n", "an already dated heading keeps its date"
  end

  def test_inserts_a_no_changes_section_before_the_first_heading
    root = build_tree(changelog: "# Changelog\n\n## [0.1.4] - 2026-09-01\n\n- Older.\n")
    path = File.join(root, "gems/poetry-ui/CHANGELOG.md")
    assert_equal :inserted, Releaser::Changelog.date(path, "0.1.5", "2026-09-19")
    text = File.read(path)
    assert_operator text.index("## [0.1.5] - 2026-09-19"), :<, text.index("## [0.1.4]")
    assert_equal Releaser::NO_CHANGES, Releaser::Changelog.section(path, "0.1.5").lines.last.strip
  end

  def test_section_is_the_body_between_headings
    root = build_tree
    path = File.join(root, "gems/poetry-charts/CHANGELOG.md")
    assert_equal "### Changed\n\n- Something in poetry-charts.", Releaser::Changelog.section(path, "0.1.5")
    assert_equal "- Older.", Releaser::Changelog.section(path, "0.1.4")
    assert_nil Releaser::Changelog.section(path, "0.0.1")
  end
end

class NotesTest < Minitest::Test
  include TreeHelper

  def test_assembles_every_gem_in_publish_order
    root = build_tree
    notes = Releaser::Notes.assemble(root, "0.1.5")
    assert notes.start_with?("# Poetry 0.1.5\n\n## poetry-core\n\n### Changed\n\n- Something in poetry-core.")
    positions = Releaser::GEMS.map { |name| notes.index("## #{name}\n") }
    assert_equal positions.sort, positions
    assert notes.end_with?("- Something in poetry.\n")
  end

  def test_a_gem_without_a_section_reads_no_changes
    root = build_tree
    File.write(File.join(root, "gems/poetry-extract/CHANGELOG.md"), "# Changelog\n\n## [0.1.4] - 2026-09-01\n\n- Older.\n")
    notes = Releaser::Notes.assemble(root, "0.1.5")
    assert_includes notes, "## poetry-extract\n\n#{Releaser::NO_CHANGES}\n"
  end

  SOURCE = "https://github.com/roboruby/poetry"

  def test_the_body_is_the_assembled_notes_while_github_takes_them
    root = build_tree
    assert_equal Releaser::Notes.assemble(root, "0.1.5"), Releaser::Notes.body(root, "0.1.5", source: SOURCE)
  end

  def test_past_the_limit_the_body_links_each_gems_section_at_the_tag_and_counts_its_entries
    root = build_tree
    File.write(File.join(root, "gems/poetry-ui/CHANGELOG.md"),
               "# Changelog\n\n## [0.1.5] - 2026-12-15\n\n### Added\n\n- One.\n- Two.\n  - A detail.\n\n" \
               "### Fixed\n\n- Three.\n\n## [0.1.4] - 2026-09-01\n\n### Added\n\n- Older.\n")
    File.write(File.join(root, "gems/poetry-island/CHANGELOG.md"), "# Changelog\n\n## [0.1.5]\n\n- Loose.\n- Also loose.\n")
    File.write(File.join(root, "gems/poetry-extract/CHANGELOG.md"),
               "# Changelog\n\n## [0.1.5] - 2026-12-15\n\n### Changed\n\n#{Releaser::NO_CHANGES}\n")
    File.write(File.join(root, "gems/poetry-agent/CHANGELOG.md"), "# Changelog\n\n## [0.1.4] - 2026-09-01\n\n- Older.\n")
    full = Releaser::Notes.assemble(root, "0.1.5")
    body = Releaser::Notes.body(root, "0.1.5", source: SOURCE, limit: full.length - 1)

    assert body.start_with?("# Poetry 0.1.5\n\nThe notes for every gem run past what a GitHub release holds, so they are " \
                            "attached as notes-0.1.5.md, and each gem's are in its changelog at the tag.\n\n" \
                            "- [poetry-core](#{SOURCE}/blob/v0.1.5/gems/poetry-core/CHANGELOG.md#015): Changed 1\n")
    lines = body.lines.grep(/\A- \[/)
    assert_equal Releaser::GEMS, lines.map { |line| line[/\A- \[([^\]]+)\]/, 1] }
    assert_includes lines, "- [poetry-ui](#{SOURCE}/blob/v0.1.5/gems/poetry-ui/CHANGELOG.md#015---2026-12-15): Added 2, Fixed 1\n"
    assert_includes lines, "- [poetry-island](#{SOURCE}/blob/v0.1.5/gems/poetry-island/CHANGELOG.md#015): 2 entries\n"
    assert_includes lines, "- [poetry-extract](#{SOURCE}/blob/v0.1.5/gems/poetry-extract/CHANGELOG.md#015---2026-12-15): no changes\n"
    assert_includes lines, "- [poetry-agent](#{SOURCE}/blob/v0.1.5/gems/poetry-agent/CHANGELOG.md): no changes\n"
    assert_equal "- [poetry](#{SOURCE}/blob/v0.1.5/CHANGELOG.md#015): Changed 1\n", lines.last
    assert body.end_with?("Changed 1\n")
  end

  def test_the_body_holds_notes_exactly_at_the_limit
    root = build_tree
    full = Releaser::Notes.assemble(root, "0.1.5")
    assert_equal full, Releaser::Notes.body(root, "0.1.5", source: SOURCE, limit: full.length)
    assert_equal 125_000, Releaser::Notes::LIMIT
  end
end

class PushTest < Minitest::Test
  def test_decision_table
    assert_equal :push, Releaser::Push.decision(nil, "abc")
    assert_equal :skip, Releaser::Push.decision("abc", "abc")
    assert_equal :abort, Releaser::Push.decision("abc", "def")
  end

  def test_a_refused_repush_settles_once_the_api_shows_the_same_checksum
    answers = [nil, nil, "abc"]
    assert_equal :skip, Releaser::Push.settle("poetry-core", "0.1.6", "abc", fetch: -> { answers.shift }, pause: 0)
  end

  def test_a_refused_repush_with_a_different_checksum_stops_the_release
    error = assert_raises(Releaser::Error) { Releaser::Push.settle("poetry-core", "0.1.6", "abc", fetch: -> { "def" }, pause: 0) }
    assert_includes error.message, "different checksum"
  end

  def test_a_refused_repush_that_never_appears_stops_the_release
    error = assert_raises(Releaser::Error) { Releaser::Push.settle("poetry-core", "0.1.6", "abc", fetch: -> {}, attempts: 2, pause: 0) }
    assert_includes error.message, "never appears"
  end
end

class SignTest < Minitest::Test
  def test_identity_is_the_workflow_ref_uri
    assert_equal "https://github.com/roboruby/poetry/.github/workflows/release.yml@refs/tags/v0.1.6",
                 Releaser::Sign.identity(repository: "roboruby/poetry", ref: "refs/tags/v0.1.6")
  end

  def test_bundle_sits_beside_the_gem
    assert_equal "pkg/poetry-core-0.1.6.gem.sigstore.json", Releaser::Sign.bundle_for("pkg/poetry-core-0.1.6.gem")
  end
end

class TagTest < Minitest::Test
  include TreeHelper

  def test_rejects_a_ref_that_is_not_the_version_tag
    root = build_tree(version: "0.1.5")
    error = assert_raises(Releaser::Error) { Releaser::Tag.verify(root, "v0.1.6", "0.1.5") }
    assert_includes error.message, "expected v0.1.5"
  end

  def test_rejects_version_files_that_disagree
    root = build_tree(version: "0.1.4")
    error = assert_raises(Releaser::Error) { Releaser::Tag.verify(root, "v0.1.5", "0.1.5") }
    assert_includes error.message, "disagree"
  end

  def test_accepts_a_tag_on_main_and_rejects_one_off_it
    root = build_tree(version: "0.1.5")
    git = ->(*args) { system("git", "-C", root, *args, out: File::NULL, err: File::NULL) || raise("git #{args.join(' ')}") }
    git.call("init", "-q", "-b", "main")
    # Git looks after a repository in the background once it is committed to,
    # and the folder is removed when the test ends.
    git.call("config", "maintenance.auto", "false")
    git.call("-c", "user.name=t", "-c", "user.email=t@example.com", "commit", "-q", "--allow-empty", "-m", "one")
    git.call("tag", "v0.1.5")
    assert Releaser::Tag.verify(root, "v0.1.5", "0.1.5", main: "main")
    git.call("checkout", "-q", "-b", "side")
    git.call("-c", "user.name=t", "-c", "user.email=t@example.com", "commit", "-q", "--allow-empty", "-m", "two")
    git.call("tag", "-f", "v0.1.5")
    error = assert_raises(Releaser::Error) { Releaser::Tag.verify(root, "v0.1.5", "0.1.5", main: "main") }
    assert_includes error.message, "not an ancestor"
  end
end

class PackageLockTest < Minitest::Test
  include TreeHelper

  def test_stamps_both_lock_versions_and_leaves_dependencies_alone
    root = build_tree(version: "0.1.5")
    lock = File.join(root, Releaser::PACKAGES.first, "package-lock.json")
    Releaser::Versions.stamp(root, "0.1.6")
    parsed = JSON.parse(File.read(lock))
    assert_equal "0.1.6", parsed["version"]
    assert_equal "0.1.6", parsed.dig("packages", "", "version")
    assert_equal "9.9.9", parsed.dig("packages", "node_modules/x", "version")
    assert_empty Releaser::Versions.mismatches(root, "0.1.6")
    lock_lines = Releaser::Versions.mismatches(root, "0.1.5").count { |line| line.include?("package-lock.json") }
    assert_equal Releaser::PACKAGES.size * 2, lock_lines, "two versions per lock disagree with the old number"
  end
end

# A package that imports another of the family names it as a peer, at the
# version both are released at.
class PeerRangeTest < Minitest::Test
  include TreeHelper

  PACKAGE = "gems/poetry-motion"

  # The tree with one package whose peers are Stimulus and the family's
  # controllers, linked by their folder as the real ones are.
  def peered(range: "0.1.5")
    build_tree(version: "0.1.5").tap do |root|
      peers = { "@hotwired/stimulus" => ">= 3.2", "@poetry/controllers" => range }
      package = { "name" => "@poetry/motion", "version" => "0.1.5", "peerDependencies" => peers,
                  "devDependencies" => { "@poetry/controllers" => "file:../poetry-core", "motion" => "14.1.0" } }
      File.write(File.join(root, PACKAGE, "package.json"), "#{JSON.pretty_generate(package)}\n")
      lock = { "name" => "@poetry/motion", "version" => "0.1.5", "lockfileVersion" => 3,
               "packages" => { "" => package, "../poetry-core" => { "name" => "@poetry/controllers", "version" => "0.1.5" },
                               "../elsewhere" => { "name" => "elsewhere", "version" => "3.0.0" },
                               "node_modules/@poetry/controllers" => { "resolved" => "../poetry-core", "link" => true } } }
      File.write(File.join(root, PACKAGE, "package-lock.json"), "#{JSON.pretty_generate(lock)}\n")
    end
  end

  def parsed(root, file) = JSON.parse(File.read(File.join(root, PACKAGE, file)))

  def test_the_stamp_writes_the_version_into_the_range_and_leaves_the_other_dependencies
    root = peered(range: ">= 0.1.2")
    Releaser::Versions.stamp(root, "0.1.6")
    package = parsed(root, "package.json")

    assert_equal({ "@hotwired/stimulus" => ">= 3.2", "@poetry/controllers" => "0.1.6" }, package["peerDependencies"])
    assert_equal({ "@poetry/controllers" => "file:../poetry-core", "motion" => "14.1.0" }, package["devDependencies"])
    assert_equal "0.1.6", package["version"]
  end

  def test_the_stamp_writes_the_lock_as_npm_would_after_it
    root = peered
    Releaser::Versions.stamp(root, "0.1.6")
    packages = parsed(root, "package-lock.json")["packages"]

    assert_equal parsed(root, "package.json")["peerDependencies"], packages.dig("", "peerDependencies")
    assert_equal "0.1.6", packages.dig("../poetry-core", "version")
    assert_equal "3.0.0", packages.dig("../elsewhere", "version"), "a folder that is not the family's"
    assert_empty Releaser::Versions.mismatches(root, "0.1.6").grep(/motion/)
    assert_empty Releaser::Versions.stamp(root, "0.1.6"), "a second stamp changes nothing"
  end

  def test_a_range_alone_that_disagrees_is_a_mismatch_and_is_stamped
    root = peered(range: ">= 0.1.2")
    files = %w[package.json package-lock.json].map { |file| File.join(root, PACKAGE, file) }

    assert_equal files.map { |file| "#{file}: \">= 0.1.2\"" }, Releaser::Versions.mismatches(root, "0.1.5")
    assert_equal files, Releaser::Versions.stamp(root, "0.1.5")
    assert_empty Releaser::Versions.mismatches(root, "0.1.5")
  end
end
