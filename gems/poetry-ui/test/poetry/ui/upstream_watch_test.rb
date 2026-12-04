# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "poetry/ui/upstream_watch"

module Poetry
  module Ui
    # The report-only upstream watch: pure token/diff mechanics. The rake
    # tasks (upstream:pin / upstream:watch) need a real checkout and stay
    # manual; everything they compute is exercised here on fixtures.
    class UpstreamWatchTest < ActiveSupport::TestCase
      TSX = <<~TSX
        import { cn } from "@/lib/utils"
        const buttonVariants = cva(
          "inline-flex items-center rounded-md",
          { variants: { size: { sm: 'h-8 px-3' } } }
        )
        const label = `gap-${size} shrink-0`
      TSX

      def test_extract_tokens_pulls_every_string_literal_flavor
        tokens = UpstreamWatch.extract_tokens(TSX)

        assert_includes tokens, "inline-flex"
        assert_includes tokens, "rounded-md"
        assert_includes tokens, "h-8", "single-quoted variant strings are scanned"
        assert_includes tokens, "shrink-0", "backtick templates are scanned"
        refute_includes tokens, "${size}", "interpolations are blanked, not tokenized"
        assert_equal tokens, tokens.uniq.sort, "deduped and sorted"
      end

      def test_diff_reports_added_removed_and_changed_families
        old_manifest = {
          "families" => { "ui/button" => %w[flex gap-2], "ui/badge" => %w[rounded] },
          "watched_files" => { "typeset.css" => "abc" }
        }
        current = {
          "families" => { "ui/button" => %w[flex gap-4], "ui/marker" => %w[border] },
          "watched_files" => { "typeset.css" => "def" }
        }

        diff = UpstreamWatch.diff(old_manifest, current)

        assert_equal ["ui/marker"], diff[:added_families]
        assert_equal ["ui/badge"], diff[:removed_families]
        assert_equal({ added: ["gap-4"], removed: ["gap-2"] }, diff[:changed]["ui/button"])
        assert_equal ["typeset.css"], diff[:watched_changed]
        assert UpstreamWatch.drift?(diff)
      end

      def test_identical_manifests_report_no_drift
        manifest = { "families" => { "ui/button" => %w[flex] }, "watched_files" => {} }

        diff = UpstreamWatch.diff(manifest, manifest)

        refute UpstreamWatch.drift?(diff)
        assert_equal ["No upstream drift since the pin."], UpstreamWatch.format_report(diff)
      end

      def test_hook_trees_are_watched_file_by_file
        Dir.mktmpdir do |root|
          hook = File.join(root, "packages/react/src/message-scroller")
          FileUtils.mkdir_p(hook)
          File.write(File.join(hook, "use-controller.ts"), "if (scrolledUp) release()\n")
          pinned = UpstreamWatch.build_manifest(root, pin: "abc", generated_at: "2026-10-28")

          assert pinned["watched_files"].key?("packages/react/src/message-scroller/use-controller.ts")

          # A guard added to the hook carries no new string literal: only the digest moves.
          File.write(File.join(hook, "use-controller.ts"), "if (scrolledUp && atEnd) release()\n")
          File.write(File.join(hook, "geometry.ts"), "export const EPSILON = 0.5\n")
          diff = UpstreamWatch.diff(pinned, UpstreamWatch.build_manifest(root, pin: nil, generated_at: nil))

          assert_equal ["packages/react/src/message-scroller/use-controller.ts"], diff[:watched_changed]
          assert_equal ["packages/react/src/message-scroller/geometry.ts"], diff[:watched_added]
          assert UpstreamWatch.drift?(diff)
          assert_includes UpstreamWatch.format_report(diff).join("\n"),
                          "CHANGED watched file: packages/react/src/message-scroller/use-controller.ts " \
                          "(ported: poetry-core message_scroller_controller.js)"
        end
      end

      def test_a_watched_file_gone_upstream_is_reported_removed
        diff = UpstreamWatch.diff({ "families" => {}, "watched_files" => { "packages/react/src/a.ts" => "abc" } },
                                  { "families" => {}, "watched_files" => {} })

        assert_equal ["packages/react/src/a.ts"], diff[:watched_removed]
        assert_includes UpstreamWatch.format_report(diff), "REMOVED watched file: packages/react/src/a.ts"
      end

      def test_verbatim_violations_flag_changed_and_removed_claimed_families
        diff = { added_families: [], removed_families: ["ui/kbd"],
                 changed: { "ui/typeset" => { added: ["x"], removed: [] } }, watched_changed: [],
                 watched_added: [], watched_removed: [] }

        violations = UpstreamWatch.verbatim_violations(diff, families: ["ui/typeset", "ui/kbd", "ui/button"])

        assert_equal ["ui/typeset", "ui/kbd"], violations
      end

      def test_format_report_names_families_and_caps_tokens
        diff = { added_families: ["ui/marker"], removed_families: [],
                 changed: { "ui/button" => { added: ("a".."z").map { |c| "tok-#{c}" }, removed: [] } },
                 watched_changed: ["typeset.css"], watched_added: [], watched_removed: [] }

        report = UpstreamWatch.format_report(diff, roster: ["button"], token_cap: 3).join("\n")

        assert_includes report, "NEW upstream family: ui/marker (not ported)"
        assert_includes report, "CHANGED: ui/button (ported)"
        assert_includes report, "(+23 more)", "token cap keeps the report readable"
        assert_includes report, "CHANGED watched file: typeset.css"
      end

      # -- a manifest read from a checkout ---------------------------------------

      def checkout(files)
        root = File.realpath(Dir.mktmpdir("upstream"))
        files.each do |path, content|
          FileUtils.mkdir_p(File.dirname(File.join(root, path)))
          File.write(File.join(root, path), content)
        end
        root
      end

      def test_a_manifest_holds_each_familys_tokens_once_under_its_path_in_the_registry
        root = checkout("apps/v4/registry/new-york-v4/ui/button.tsx" => %(cva("flex gap-2", { a: 'flex h-8' })\n),
                        "apps/v4/registry/new-york-v4/ui/notes.md" => %("not-a-family"\n))
        manifest = UpstreamWatch.build_manifest(root, pin: "abc123", generated_at: "2026-12-04")

        assert_equal %w[abc123 2026-12-04], manifest.values_at("pin", "generated_at")
        assert_equal({ "new-york-v4/ui/button" => %w[flex gap-2 h-8] }, manifest["families"])
      ensure
        FileUtils.remove_entry(root)
      end

      def test_a_watched_file_is_its_digest_and_one_that_is_not_there_is_nil
        watched = UpstreamWatch::WATCHED_FILES.first
        there = checkout(watched => "p { margin: 0 }\n")
        gone = checkout({})

        assert_equal({ watched => Digest::SHA256.hexdigest("p { margin: 0 }\n") },
                     UpstreamWatch.build_manifest(there, pin: "a", generated_at: "b")["watched_files"])
        assert_equal({ watched => nil },
                     UpstreamWatch.build_manifest(gone, pin: "a", generated_at: "b")["watched_files"])
      ensure
        [there, gone].each { |root| FileUtils.remove_entry(root) }
      end

      # -- the diff, at its edges -----------------------------------------------------

      def test_a_family_that_only_gained_or_only_lost_tokens_has_changed_and_one_that_kept_them_has_not
        old = { "families" => { "ui/gained" => %w[a], "ui/lost" => %w[a b], "ui/kept" => %w[a] } }
        now = { "families" => { "ui/gained" => %w[a b], "ui/lost" => %w[a], "ui/kept" => %w[a] } }
        diff = UpstreamWatch.diff(old, now)

        assert_equal({ "ui/gained" => { added: %w[b], removed: [] }, "ui/lost" => { added: [], removed: %w[b] } },
                     diff[:changed])
        assert UpstreamWatch.drift?(diff), "changed families alone are drift"
      end

      def test_watched_files_that_changed_are_sorted_and_one_still_there_is_not_removed
        old = { "watched_files" => { "b.css" => "1", "a.css" => "1", "same.css" => "1", "gone.css" => "1" } }
        now = { "watched_files" => { "b.css" => "2", "a.css" => "2", "same.css" => "1" } }
        diff = UpstreamWatch.diff(old, now)

        assert_equal [%w[a.css b.css], %w[gone.css]], diff.values_at(:watched_changed, :watched_removed)
      end

      # -- the report, at its edges ------------------------------------------------------

      def test_the_report_names_what_came_and_went_and_sorts_what_changed
        diff = { added_families: [], removed_families: %w[ui/old-thing], watched_changed: [],
                 watched_added: %w[packages/react/src/new.ts], watched_removed: [],
                 changed: { "ui/zebra" => { added: %w[a], removed: [] }, "ui/apple" => { added: [], removed: %w[b] } } }

        assert_equal ["REMOVED upstream family: ui/old-thing (not ported)", "CHANGED: ui/apple (not ported)", "  - b",
                      "CHANGED: ui/zebra (not ported)", "  + a", "NEW watched file: packages/react/src/new.ts"],
                     UpstreamWatch.format_report(diff)
      end

      def test_tokens_up_to_the_cap_are_listed_and_more_are_counted
        changed = ->(tokens) { { "ui/button" => { added: tokens, removed: [] } } }
        report = lambda do |tokens|
          UpstreamWatch.format_report(UpstreamWatch.diff({ "families" => { "ui/button" => [] } },
                                                         { "families" => changed.call(tokens).transform_values do
                                                           tokens
                                                         end }),
                                      token_cap: 2).last
        end

        assert_equal "  + a b", report.call(%w[a b])
        assert_equal "  + a b (+1 more)", report.call(%w[a b c])
      end
    end
  end
end
