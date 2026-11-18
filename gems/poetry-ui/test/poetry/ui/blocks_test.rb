# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    # The block gates: every shipped block is held to a stricter
    # standard than consumer templates - ZERO check findings (not just zero
    # errors) with the full production catalog, a clean render through the
    # app, and a registry entry whose metadata stays source-derived.
    class BlocksTest < Minitest::Test
      def templates
        Dir.glob(Poetry::Ui.root.join(Poetry::Ui::BLOCKS_DIR, "*.html.erb").to_s)
      end

      def registry_blocks
        @registry_blocks ||= YAML.safe_load_file(
          Poetry::Ui.root.join(Poetry::Core::Registry::RELATIVE_PATH)
        ).fetch("blocks")
      end

      def test_the_shipped_blocks_roster
        assert_equal %w[action-bar app-shell chat dashboard data-index destructive-panel page-header pricing
                        section-card stepper top-nav],
                     registry_blocks.keys.sort
      end

      def test_every_block_lints_clean_with_the_full_production_catalog
        catalog = Poetry::Core::Check::Catalog.from_registry(
          Poetry::Ui.root,
          helpers: ComponentsHelper.public_instance_methods(false).grep(/\Apoetry_/),
          icon_names: Poetry::Core::Icons.set.names
        )
        findings = templates.to_h do |path|
          [File.basename(path), Poetry::Core::Check.lint(File.read(path), catalog: catalog)]
        end
        dirty = findings.reject { |_path, list| list.empty? }

        assert_empty dirty.transform_values { |list| list.map { |f| "#{f.rule}:#{f.line}" } },
                     "blocks are held to zero findings, warnings included"
      end

      def test_every_block_renders_through_the_app
        templates.each do |path|
          html = BlocksController.render(inline: File.read(path), layout: nil)

          assert_operator html.bytesize, :>, 500, "#{File.basename(path)} rendered suspiciously little"
        end
      end

      def test_registry_metadata_is_source_derived_and_templates_exist
        registry_blocks.each do |name, entry|
          template = Poetry::Ui.root.join(entry.fetch("template"))

          assert_predicate template, :exist?, "#{name}: template path must resolve"
          assert_match(/\A<%#\s*poetry:block title="#{Regexp.escape(entry["title"])}"/,
                       template.read, "#{name}: title comes from the template header")
          assert_operator entry.fetch("components").size, :>=, 2,
                          "#{name}: a block composes components - a near-empty list means the fold broke"
        end
      end

      # Locked: every block renders DesignLint-clean (the
      # app_shell h1->h3 lesson - source lint cannot see Card internals,
      # so blocks are held at the rendered tier).
      def test_every_block_renders_design_lint_clean
        templates.each do |path|
          html = BlocksController.render(inline: File.read(path), layout: nil)
          findings = Poetry::Core::DesignLint.lint(html)

          assert_empty findings.map(&:rule), "#{File.basename(path)} must render DesignLint-clean"
        end
      end

      # The page the mixed-status-weight rule was written for: the archived
      # v1.1 table arm put a destructive pill, solid in the default theme
      # then, into a soft status column, and it shipped past every other
      # gate. The default theme draws that pill soft now, as the other
      # eight always did, so the page that was the rule's fixture is a
      # consistent set and the rule is quiet on it. What the rule still
      # measures a status set against is the default variant's solid pill.
      def test_the_v11_table_arm_reads_as_one_status_set_now_the_error_pill_is_soft
        source = Poetry::Ui.root.join("eval/results/2026-07-09-v11/generated/table/poetry.html.erb").read
        html = BlocksController.render(inline: source, layout: nil)

        assert_includes html, %(data-variant="destructive"), "the page still mixes the error pill into its statuses"
        refute_includes Poetry::Core::DesignLint.lint(html).map(&:rule), "mixed-status-weight"

        solid = html.sub(%(data-variant="destructive"), %(data-variant="default"))

        assert_includes Poetry::Core::DesignLint.lint(solid).map(&:rule), "mixed-status-weight"
      end

      def test_the_app_shell_block_consumes_the_returned_sidebar_wrapper_marker
        source = Poetry::Ui.root.join(Poetry::Ui::BLOCKS_DIR, "app_shell.html.erb").read

        assert_includes source, "group-has-data-[collapsible=icon]/sidebar-wrapper:",
                        "the marker ships only WITH its consumer"
        assert_includes Poetry::Ui::Sidebar::Style.css(:wrapper), "group/sidebar-wrapper"
      end

      # The chat block is the page half of a contract: a host appends rows
      # to the transcript and redraws the composer action slot by id, and
      # the slot is drawn from the status the host passes.
      def test_the_chat_block_carries_the_ids_the_server_targets
        source = Poetry::Ui.root.join(Poetry::Ui::BLOCKS_DIR, "chat.html.erb").read
        idle = BlocksController.render(inline: source, layout: nil)
        running = BlocksController.render(inline: source, layout: nil,
                                          locals: { url: "/chat", stop_url: "/chat/stop", status: :running })

        assert_includes idle, %(id="chat-thread-messages")
        assert_includes idle, %(id="chat-action")
        refute_includes idle, "data-running"
        assert_includes running, "data-running"
        assert_includes running, %(action="/chat")
        assert_includes running, %(action="/chat/stop")
      end

      # The welcome shows while the transcript holds no row, by a rule that
      # reads the rows: the rule ships only with the slot name it reads.
      def test_the_chat_block_welcome_reads_the_transcript_rows
        source = Poetry::Ui.root.join(Poetry::Ui::BLOCKS_DIR, "chat.html.erb").read

        assert_includes source, "group-has-data-[slot=message-scroller-item]/chat:hidden"
        assert_includes BlocksController.render(inline: source, layout: nil), %(data-slot="message-scroller-item")
      end

      # "New chat" in the sample is a plain link to ?new: the block renders
      # without its sample rows, so the welcome and its prompts are what a
      # new conversation shows, with no server code behind it.
      def test_the_chat_block_opens_on_its_welcome_for_a_new_chat
        source = Poetry::Ui.root.join(Poetry::Ui::BLOCKS_DIR, "chat.html.erb").read
        fresh = BlocksController.renderer.new("QUERY_STRING" => "new").render(inline: source, layout: nil)

        refute_includes fresh, %(data-slot="message-scroller-item")
        assert_includes fresh, %(id="chat-thread-messages")
        assert_equal 3, fresh.scan(%(data-slot="composer-prompt")).size
        assert_includes source, %(new_chat_url: "?new")
        assert_includes BlocksController.render(inline: source, layout: nil), %(href="?new")
      end

      # rows: is the host's messages. Passed, they are the transcript and
      # the sample rows are left out; passed as nil (a collection render
      # of no message answers nil) the block opens on its welcome, which
      # an absent local would have filled with the sample.
      def test_the_chat_block_renders_the_hosts_rows_in_place_of_the_sample
        source = Poetry::Ui.root.join(Poetry::Ui::BLOCKS_DIR, "chat.html.erb").read
        row = %(<div data-slot="message-scroller-item" data-message-id="mine">mine</div>).html_safe
        given = BlocksController.render(inline: source, layout: nil, locals: { rows: row })
        none = BlocksController.render(inline: source, layout: nil, locals: { rows: nil })

        assert_equal 1, given.scan(%(data-slot="message-scroller-item")).size
        assert_includes given, %(data-message-id="mine")
        refute_includes none, %(data-slot="message-scroller-item")
        assert_equal 3, none.scan(%(data-slot="composer-prompt")).size
      end

      def test_the_chat_block_sends_new_chat_where_the_host_says
        source = Poetry::Ui.root.join(Poetry::Ui::BLOCKS_DIR, "chat.html.erb").read
        html = BlocksController.render(inline: source, layout: nil, locals: { new_chat_url: "/chats/new" })

        assert_includes html, %(href="/chats/new")
        refute_includes html, %(href="?new")
      end

      def test_served_llms_text_carries_the_blocks_catalog
        # The controller's own construction (the shared-builder rule): the
        # served index must carry the blocks section, not just the committed
        # registry file.
        index = LlmsController.new.send(:llms_text).index

        assert_includes index, "## Blocks"
        assert_includes index, "(`data-index`)"
      end
    end
  end
end
