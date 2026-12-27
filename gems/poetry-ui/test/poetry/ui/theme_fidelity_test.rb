# frozen_string_literal: true

require "test_helper"
require "poetry/ui/theme_fidelity"
require "timeout"
require "tmpdir"

module Poetry
  module Ui
    # The theme fidelity contract on two small stylesheets: the parse, the
    # diff between a source and a port, and the reconciliation of that diff
    # against a record.
    class ThemeFidelityTest < ActiveSupport::TestCase
      UPSTREAM = <<~CSS
        /* the source */
        .cn-button { @apply inline-flex gap-2; color: red; }
        .dark .cn-card { @apply bg-black; }
      CSS

      POETRY = <<~CSS
        .cn-button {
          @apply inline-flex;
          color: blue;
        }
        .cn-badge { @apply px-2; }
      CSS

      test "the diff names the selectors only one side has and each shared selector's changes" do
        diff = ThemeFidelity.diff(ThemeFidelity.parse_css(UPSTREAM), ThemeFidelity.parse_css(POETRY))

        assert_equal ["[dark] .dark .cn-card"], diff["missing_selectors"]
        assert_equal [".cn-badge"], diff["poetry_selectors"]
        assert_equal({ ".cn-button" => { "dropped" => ["gap-2"], "raw_dropped" => ["color: red"],
                                         "raw_added" => ["color: blue"] } }, diff["rules"])
      end

      test "a matching record with reasons reconciles clean" do
        diff = ThemeFidelity.diff(ThemeFidelity.parse_css(UPSTREAM), ThemeFidelity.parse_css(POETRY))
        recorded = {
          "missing_selectors" => { "list" => ["[dark] .dark .cn-card"], "reason" => "no dark card" },
          "poetry_selectors" => { "list" => [".cn-badge"], "reason" => "an extra" },
          "rules" => { ".cn-button" => { "dropped" => ["gap-2"], "raw_dropped" => ["color: red"],
                                         "raw_added" => ["color: blue"], "reason" => "our own gap" } }
        }
        findings = []
        ThemeFidelity.send(:verify_selector_lists, "amber", diff, recorded, findings)
        ThemeFidelity.send(:verify_rules, "amber", diff, recorded, findings)

        assert_empty findings
      end

      test "an unrecorded, a stale and an unreasoned deviation each read as a finding" do
        diff = ThemeFidelity.diff(ThemeFidelity.parse_css(UPSTREAM), ThemeFidelity.parse_css(POETRY))
        recorded = {
          "poetry_selectors" => { "list" => [".cn-badge", ".cn-gone"] },
          "rules" => { ".cn-button" => { "dropped" => %w[gap-2 shadow], "raw_added" => ["color: blue"] },
                       ".cn-old" => { "added" => ["p-2"], "reason" => "stale" } }
        }
        findings = []
        ThemeFidelity.send(:verify_selector_lists, "amber", diff, recorded, findings)
        ThemeFidelity.send(:verify_rules, "amber", diff, recorded, findings)

        assert_includes findings,
                        "amber: missing selectors [dark] .dark .cn-card is not recorded - add it with a reason"
        assert_includes findings, "amber: recorded poetry selectors .cn-gone no longer differs - stale entry"
        assert_includes findings, "amber: poetry selectors needs a reason"
        assert_includes findings, "amber: .cn-button raw_dropped not recorded: color: red"
        assert_includes findings, "amber: .cn-button recorded dropped now stale: shadow"
        assert_includes findings, "amber: .cn-button needs a reason"
        assert_includes findings, "amber: recorded deviation for .cn-old no longer exists - stale entry"
      end

      # -- the parse, rule by rule ------------------------------------------------

      # A stylesheet's rules, within two seconds: a parse that stopped
      # taking what it has read would never end.
      def parsed(css)
        Timeout.timeout(2) { ThemeFidelity.parse_css(css) }
      end

      test "a rule holds its utilities and its declarations and nothing else it was given" do
        rules = parsed(<<~CSS)
          :root { --radius: 4px; }

          .cn-button {
            @apply  inline-flex gap-2;
            color: red;
            @custom a:b;
            composes other;
          }
        CSS

        assert_equal [".cn-button"], rules.keys
        assert_equal [Set["inline-flex", "gap-2"], Set["color: red"]], rules[".cn-button"].values_at("apply", "raw")
      end

      test "a nested rule is named by its innermost selector, without the ampersand" do
        rules = parsed(".cn-card { .cn-title { color: red; } & .cn-foot { color: blue; } }")

        assert_equal [".cn-title", ".cn-foot"], rules.keys
      end

      test "a rule under the dark class or beside it is a dark rule" do
        rules = parsed(".dark { .cn-card { color: red; } }\n.dark .cn-badge { color: red; }\n.cn-pill { color: red; }")

        assert_equal ["[dark] .cn-card", "[dark] .dark .cn-badge", ".cn-pill"], rules.keys
      end

      # -- the diff, entry by entry ----------------------------------------------------

      test "a shared selector is recorded with only the kinds that differ, and one that agrees is not" do
        rule = ->(apply, raw) { { "apply" => Set.new(apply), "raw" => Set.new(raw) } }
        upstream = { ".cn-z" => rule.call(%w[a b], []), ".cn-same" => rule.call(%w[a], ["color: red"]),
                     ".cn-a" => rule.call(%w[a], []), ".cn-m" => rule.call([], ["color: red"]),
                     ".cn-r" => rule.call([], []) }
        poetry = { ".cn-z" => rule.call(%w[a], []), ".cn-same" => rule.call(%w[a], ["color: red"]),
                   ".cn-a" => rule.call(%w[a c], []), ".cn-m" => rule.call([], []),
                   ".cn-r" => rule.call([], ["color: blue"]) }

        assert_equal [[".cn-a", { "added" => ["c"] }], [".cn-m", { "raw_dropped" => ["color: red"] }],
                      [".cn-r", { "raw_added" => ["color: blue"] }], [".cn-z", { "dropped" => ["b"] }]],
                     ThemeFidelity.diff(upstream, poetry)["rules"].to_a
      end

      # -- the record, at its edges ------------------------------------------------------

      test "a kind with no selector needs no reason, and a reason of spaces is none" do
        nothing = { "missing_selectors" => [], "poetry_selectors" => [], "rules" => {} }
        spaces = { "missing_selectors" => [".cn-a"], "poetry_selectors" => [],
                   "rules" => { ".cn-b" => { "added" => ["p-2"] } } }
        recorded = { "missing_selectors" => { "list" => [".cn-a"], "reason" => "  " },
                     "rules" => { ".cn-b" => { "added" => ["p-2"], "reason" => " " } } }

        assert_empty reconciled(nothing, {})
        assert_equal ["amber: missing selectors needs a reason", "amber: .cn-b needs a reason"],
                     reconciled(spaces, recorded)
      end

      test "a rule that deviates and is nowhere in the record is a finding" do
        diff = { "missing_selectors" => [], "poetry_selectors" => [],
                 "rules" => { ".cn-new" => { "added" => ["p-2"] } } }

        assert_equal ["amber: .cn-new deviates but is not recorded - add it with a reason"], reconciled(diff, {})
      end

      # -- the gate over a gem's own files --------------------------------------------------

      test "the gate reads the one snapshot, each theme's stylesheet and the record" do
        root = gem_with(snapshot: { ".cn-button" => { "apply" => %w[flex], "raw" => [] } },
                        css: ".cn-button { @apply flex; }\n", deviations: {})

        assert_empty ThemeFidelity.verify(root)
        theme = ThemeFidelity::THEMES.first
        File.write(File.join(root, "themes", "#{theme}.css"),
                   ".cn-button { @apply flex gap-2; }\n.cn-extra { color: red; }\n")

        assert_equal ["#{theme}: poetry selectors .cn-extra is not recorded - add it with a reason",
                      "#{theme}: poetry selectors needs a reason",
                      "#{theme}: .cn-button deviates but is not recorded - add it with a reason"],
                     ThemeFidelity.verify(root)
      ensure
        FileUtils.remove_entry(root)
      end

      test "no snapshot or two of them stops the gate by name" do
        root = gem_with(snapshot: {}, css: "", deviations: {})
        File.write(File.join(root, ThemeFidelity::DIR, "upstream-other.json"), "{}")
        two = assert_raises(RuntimeError) { ThemeFidelity.snapshot_path(root) }
        Dir.glob(File.join(root, ThemeFidelity::DIR, "upstream-*.json")).each { |file| File.delete(file) }
        none = assert_raises(RuntimeError) { ThemeFidelity.snapshot_path(root) }

        assert_equal ["expected exactly one config/theme_fidelity/upstream-<pin>.json, found 2",
                      "expected exactly one config/theme_fidelity/upstream-<pin>.json, found 0"],
                     [two.message, none.message]
      ensure
        FileUtils.remove_entry(root)
      end

      test "a snapshot is each theme's rules at the pin, sorted, and a theme with no source stops it" do
        root = gem_with(snapshot: {}, css: "", deviations: {})
        checkout = source_at_a_pin(".cn-button { @apply gap-2 flex; color: red; }\n")
        path = ThemeFidelity.write_snapshot(root, checkout: checkout, pin: "HEAD")
        written = JSON.parse(File.read(path))

        assert_equal File.join(root, ThemeFidelity::DIR, "upstream-HEAD.json"), path
        assert_equal ["HEAD", ThemeFidelity::THEMES], [written["pin"], written["themes"].keys]
        assert_equal({ ".cn-button" => { "apply" => %w[flex gap-2], "raw" => ["color: red"] } },
                     written["themes"].values.uniq.first)
        error = assert_raises(RuntimeError) do
          quietly do
            ThemeFidelity.write_snapshot(root, checkout: root, pin: "HEAD")
          end
        end

        assert_equal "no source for #{ThemeFidelity::THEMES.first} at HEAD", error.message
      ensure
        [root, checkout].each { |dir| FileUtils.remove_entry(dir) }
      end

      # The findings of one theme's diff against its record.
      def reconciled(diff, recorded)
        findings = []
        ThemeFidelity.send(:verify_selector_lists, "amber", diff, recorded, findings)
        ThemeFidelity.send(:verify_rules, "amber", diff, recorded, findings)
        findings
      end

      # A gem's root with one snapshot, the same stylesheet for every theme, and a record.
      def gem_with(snapshot:, css:, deviations:)
        root = File.realpath(Dir.mktmpdir("theme-fidelity"))
        FileUtils.mkdir_p([File.join(root, ThemeFidelity::DIR), File.join(root, "themes")])
        themes = ThemeFidelity::THEMES.to_h { |theme| [theme, snapshot] }
        File.write(File.join(root, ThemeFidelity::DIR, "upstream-abc.json"),
                   JSON.generate("pin" => "abc", "themes" => themes))
        File.write(File.join(root, ThemeFidelity::DIR, "deviations.yml"), YAML.dump(deviations))
        ThemeFidelity::THEMES.each { |theme| File.write(File.join(root, "themes", "#{theme}.css"), css) }
        root
      end

      # A checkout whose one commit holds that stylesheet as every theme's source.
      def source_at_a_pin(css)
        checkout = File.realpath(Dir.mktmpdir("theme-source"))
        styles = File.join(checkout, "apps/v4/registry/styles")
        FileUtils.mkdir_p(styles)
        ThemeFidelity::THEMES.each { |theme| File.write(File.join(styles, "style-#{theme}.css"), css) }
        # Git looks after a repository in the background once it is committed to,
        # and the folder is removed when the test ends.
        git = ["git", "-C", checkout, "-c", "user.name=test", "-c", "user.email=test@example.com", "-c",
               "commit.gpgsign=false", "-c", "maintenance.auto=false"]
        system(*git.first(3), "init", "--quiet", exception: true)
        system(*git, "add", ".", exception: true)
        system(*git, "commit", "--quiet", "-m", "styles", exception: true)
        checkout
      end

      # The block's value, without what git says on the way.
      def quietly(&)
        value = nil
        capture_subprocess_io { value = yield }
        value
      end
    end
  end
end
