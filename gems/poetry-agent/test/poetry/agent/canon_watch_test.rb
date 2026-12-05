# frozen_string_literal: true

require "test_helper"
require_relative "../../../rakelib/canon_watch"

module Poetry
  module Agent
    # The upstream watch through CanonAgent, with no network: the pins it
    # writes from the watch manifest and the vendoring manifests, the
    # committed canon.json held to them, what it sends and how it reads a
    # refusal, and the report's words for drift, for what the registry
    # cannot see and for the changes published since the cursor.
    class CanonWatchTest < Minitest::Test
      GEM_ROOT = File.expand_path("../../..", __dir__)

      # A watch manifest: two trees and the gem's version, as upstream:pin writes them.
      def watch
        { "generated_at" => "2026-11-09",
          "ag-ui" => { "pin" => "ecc6ba16d", "files" => { "spec/1.0/schema.json" => "a" * 64 },
                       "directories" => { "spec/1.0/fixtures" => "b" * 64 },
                       "tokens" => { "middlewares/a2ui-middleware/src/types.ts" => %w[surfaceId createSurface] } },
          "webmcp" => { "pin" => "f2f2ae229", "files" => { "index.bs" => "c" * 64 }, "directories" => {},
                        "tokens" => { "index.bs" => ["registerTool("] } },
          "mcp" => { "version" => "1.9.0" } }
      end

      def pin(manifest, spec)
        manifest["pins"].find { |entry| entry["spec"] == spec }
      end

      # An answer: one pin with every kind of drift, one that holds, one the registry does not know.
      def answer
        { "canon" => 1, "since" => "c_000010", "cursor" => "c_000042", "count" => 3, "attention" => 2,
          "pins" => [drifted, held, { "spec" => "nope", "state" => "unknown_spec",
                                      "message" => "no entry is named nope" }] }
      end

      def held
        { "spec" => "webmcp", "name" => "WebMCP", "attention" => false,
          "track" => { "following" => "head", "newest_revision" => nil, "latest" => "Draft, 13 November" },
          "files" => [{ "path" => "index.bs", "state" => "unchanged" }],
          "tokens" => [{ "path" => "index.bs", "token" => "registerTool(", "state" => "present" }],
          "events" => { "since" => "c_000010", "count" => 0, "total" => 0, "items" => [] } }
      end

      def drifted
        { "spec" => "a2ui", "name" => "Agent-to-User Interface", "attention" => true,
          "revision" => { "pinned" => "v0.9", "state" => "superseded", "superseded_by" => { "label" => "v1.0" },
                          "edited_after_release" => true },
          "files" => [{ "path" => "conformance/core/actions.yaml", "state" => "unchanged" },
                      { "path" => "conformance/core/functions.yaml", "state" => "changed",
                        "changed_at" => "2026-11-17T10:00:00Z", "diff" => { "html" => "https://canonagent.com/d/1" } },
                      { "path" => "catalogs/basic/v1/examples/a.json", "state" => "not_watched" }],
          "tokens" => [{ "path" => "types.ts", "token" => "surfaceId", "state" => "present" },
                       { "path" => "types.ts", "token" => "createSurface", "state" => "absent" },
                       { "path" => "index.ts", "token" => "a2ui_operations", "state" => "not_watched" }],
          "events" => { "since" => "c_000010", "count" => 3, "total" => 7, "items" => [
            { "impact" => "editorial", "occurred_at" => "2026-11-12T00:00:00Z", "title" => "A2UI: a typo" },
            { "impact" => "behavioral", "occurred_at" => "2026-11-10T00:00:00Z", "title" => "A2UI: 3 files edited",
              "urls" => { "html" => "https://canonagent.com/events/b" } },
            { "impact" => "breaking", "occurred_at" => "2026-11-11T00:00:00Z", "title" => "A2UI: 47 files edited",
              "urls" => { "html" => "https://canonagent.com/events/a" } }
          ] } }
      end

      def test_the_pins_carry_each_protocols_revision_files_and_tokens
        manifest = CanonWatch.manifest(watch, gem_root: GEM_ROOT, cursor: "c_000010")

        assert_equal [CanonWatch::SCHEMA, 1, "c_000010"], manifest.values_at("$schema", "canon", "cursor")
        assert_equal(%w[ag-ui webmcp mcp a2ui mcp-apps], manifest["pins"].map { |entry| entry["spec"] })
        ag_ui = pin(manifest, "ag-ui")

        assert_equal "1.0", ag_ui["revision"]
        assert_equal({ "spec/1.0/schema.json" => "sha256:#{"a" * 64}" }, ag_ui["files"])
        assert_equal({ "middlewares/a2ui-middleware/src/types.ts" => %w[surfaceId createSurface] }, ag_ui["tokens"])
        refute ag_ui.key?("directories"), "a directory has no pin: the checkout watch reads the trees"
        assert_equal ["head", nil], pin(manifest, "webmcp").values_at("track", "revision")
        assert_equal({ "spec" => "mcp", "revision" => "2026-07-28" }, pin(manifest, "mcp"))
      end

      def test_the_vendored_files_are_pinned_from_their_sums
        manifest = CanonWatch.manifest(watch, gem_root: GEM_ROOT)
        sums = File.readlines(File.join(GEM_ROOT, "test/fixtures/a2ui/upstream/SHA256SUMS"), chomp: true)
        files = pin(manifest, "a2ui")["files"]

        refute manifest.key?("cursor"), "no cursor until a check has been acted on"
        assert_equal sums.size, files.size
        sum, file = sums.first.split("  ", 2)

        assert_equal "sha256:#{sum}", files[file]
        assert_equal ["specification/2026-01-26/apps.mdx", "src/generated/schema.json"],
                     pin(manifest, "mcp-apps")["files"].keys
      end

      def test_the_committed_pins_are_the_manifests_written_out
        committed = JSON.parse(File.read(File.join(GEM_ROOT, "canon.json")))
        built = CanonWatch.manifest(JSON.parse(File.read(File.join(GEM_ROOT, "config/upstream_watch.json"))),
                                    gem_root: GEM_ROOT, cursor: committed["cursor"])

        assert_equal built, committed, "canon.json is behind its manifests: run rake upstream:canon:pin"
        assert(committed["pins"].all? { |entry| entry.fetch("files", {}).size <= 200 },
               "the registry reads at most 200 files a pin")
        assert committed["cursor"].nil? || committed["cursor"].match?(CanonWatch::CURSOR)
      end

      def test_a_check_posts_the_pins_and_reads_the_answer
        sent = nil
        transport = lambda do |endpoint, body, headers|
          sent = [endpoint, JSON.parse(body), headers]
          [200, JSON.generate(answer)]
        end
        manifest = CanonWatch.manifest(watch, gem_root: GEM_ROOT)

        assert_equal "c_000042", CanonWatch.check(manifest, transport: transport)["cursor"]
        assert_equal [CanonWatch::ENDPOINT, manifest], sent.first(2)
        assert_equal ["application/json", "application/json"], sent.last.values_at("Content-Type", "Accept")
        refute_match(%r{@|/}, sent.last["User-Agent"], "the request names the tool, nobody and no address")
      end

      def test_a_check_can_ask_for_the_registrys_own_report
        accept = nil
        transport = lambda do |_endpoint, _body, headers|
          accept = headers["Accept"]
          [200, "# Pin check\n"]
        end

        assert_equal "# Pin check\n",
                     CanonWatch.check({ "canon" => 1, "pins" => [] }, markdown: true, transport: transport)
        assert_equal "text/markdown", accept
      end

      def test_a_refusal_is_raised_with_what_the_registry_said
        refused = JSON.generate({ "error" => "bad_request", "message" => "the body is not a pin manifest",
                                  "errors" => [{ "at" => "pins/0", "message" => "names no spec" }] })
        error = assert_raises(CanonWatch::Error) { CanonWatch.check({}, transport: ->(*) { [400, refused] }) }
        assert_equal "the pin check answered 400: the body is not a pin manifest; pins/0 names no spec", error.message

        error = assert_raises(CanonWatch::Error) { CanonWatch.check({}, transport: ->(*) { [429, "slow down"] }) }
        assert_equal "the pin check answered 429: slow down", error.message

        error = assert_raises(CanonWatch::Error) { CanonWatch.check({}, transport: ->(*) { [200, "<html>"] }) }
        assert_match(/not JSON/, error.message)
      end

      def test_an_address_that_cannot_be_reached_is_raised_as_the_watchs_error
        error = assert_raises(CanonWatch::Error) do
          CanonWatch.post("http://127.0.0.1:9/api/v1/pins/check", "{}", {})
        end
        assert_match(%r{http://127\.0\.0\.1:9/api/v1/pins/check could not be reached}, error.message)
      end

      def test_drift_is_a_moved_revision_a_changed_file_or_a_vanished_token
        assert CanonWatch.drift?(drifted)
        refute CanonWatch.drift?(held)
        assert CanonWatch.drift?(answer["pins"][2]), "a pin the registry could not resolve needs a look"
        assert CanonWatch.drift?(held.merge("tokens" => [{ "state" => "absent" }]))
        edited = held.merge("revision" => { "state" => "current", "edited_after_release" => true })

        refute CanonWatch.drift?(edited), "edited after its release once and not since the cursor: said, not drift"
        assert CanonWatch.drift?(edited.merge("events" => { "items" => [{ "kind" => "edit_after_release" }] }))
        refute CanonWatch.drift?(held.merge("files" => [{ "path" => "x", "state" => "not_watched" }])),
               "a file the registry does not watch is a gap, not drift"
      end

      def test_the_report_names_what_moved_and_counts_the_rest
        report = CanonWatch.summarize(answer)

        assert_includes report, "canon: 3 pins checked at c_000042 (changes published after c_000010); 2 with drift"
        assert_includes report, "a2ui (Agent-to-User Interface): drift"
        assert_includes report, "  revision v0.9: superseded by v1.0, edited after its release"
        assert_includes report, "  files: 1 unchanged, 1 changed, 1 not watched"
        assert_includes report, "    changed 2026-11-17 conformance/core/functions.yaml https://canonagent.com/d/1"
        assert_includes report, "    not watched by the registry: catalogs/basic/v1/examples/a.json"
        assert_includes report, "  tokens: 1 present, 1 absent, 1 not watched"
        assert_includes report, "    gone from types.ts: createSurface"
        assert_includes report, "  changes: the newest 3 of 7 (1 editorial, 1 behavioral, 1 breaking)"
        assert_operator report.index("2026-11-11 breaking: A2UI: 47 files edited https://canonagent.com/events/a"), :<,
                        report.index("2026-11-10 behavioral: A2UI: 3 files edited https://canonagent.com/events/b")
        refute_includes report, "a typo"
        assert_includes report, "canon: when this is acted on, rake upstream:canon:pin CURSOR=c_000042"
      end

      def test_the_report_says_when_a_pin_holds_and_when_one_was_not_checked
        report = CanonWatch.summarize(answer.merge("since" => nil))

        assert_includes report, "(no cursor yet, so the newest changes)"
        assert_includes report, "webmcp (WebMCP): no drift\n  following the head; newest labelled revision " \
                                "Draft, 13 November\n  files: 1 unchanged\n  tokens: 1 present"
        assert_includes report, "nope: not checked, no entry is named nope"
      end

      def test_a_long_list_is_cut_and_counted
        files = Array.new(11) do |n|
          { "path" => "f#{n}", "state" => "changed", "changed_at" => "2026-11-17T00:00:00Z" }
        end
        unseen = Array.new(10) { |n| { "path" => "u#{n}", "state" => "not_watched" } }
        lines = CanonWatch.file_lines(files + unseen)

        assert_equal "  files: 11 changed, 10 not watched", lines.first
        assert_includes lines, "    changed 2026-11-17 f7"
        refute_includes lines, "    changed 2026-11-17 f8"
        assert_includes lines, "    and 3 more"
        assert_equal "    not watched by the registry: u0, u1, u2, u3, u4, u5, u6, u7 and 2 more", lines.last
        assert_equal "  revision 9: unknown to the registry (it knows 1.0, 1.1)",
                     CanonWatch.revision_line({ "pinned" => "9", "state" => "unknown", "known" => %w[1.0 1.1] })
      end
    end
  end
end
