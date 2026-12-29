# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module MessageScroller
      class ComponentTest < ViewComponent::TestCase
        def render_scroller(**, &)
          render_inline(Component.new(id: "chat", **), &).to_html
        end

        def test_renders_the_contract_surface
          html = render_scroller { "rows" }

          assert_includes html, 'data-component="message_scroller"'
          assert_includes html, 'data-controller="poetry--core--message-scroller"'
          %w[message-scroller message-scroller-viewport message-scroller-content
             message-scroller-spacer message-scroller-button].each do |slot|
            assert_includes html, %(data-slot="#{slot}"), slot
          end
        end

        def test_the_wrapper_opts_into_following_the_controller_does_not
          html = render_scroller { "x" }

          # The controller's default is the source-faithful false; poetry's
          # chat posture renders the value true explicitly.
          assert_includes html, 'data-poetry--core--message-scroller-auto-scroll-value="true"'
          assert_includes render_scroller(auto_scroll: false) { "x" },
                          'data-poetry--core--message-scroller-auto-scroll-value="false"'
        end

        def test_the_opening_position_hold_rides_the_root_and_the_viewport
          fragment = Nokogiri::HTML5.fragment(render_scroller { "x" })
          root = fragment.css('[data-slot="message-scroller"]').first
          viewport = fragment.css('[data-slot="message-scroller-viewport"]').first

          # :end (the default) renders the hold on both elements; the
          # viewport's dictionary hides it until the controller lands the
          # position, the noscript pair lifts it when scripts are off.
          assert_equal "", root["data-pending-scroll"]
          assert_equal "", viewport["data-pending-scroll"]
          assert_includes viewport["class"], "data-pending-scroll:invisible"
          assert_includes viewport["class"], "noscript:data-pending-scroll:visible"

          anchored = Nokogiri::HTML5.fragment(render_scroller(default_scroll_position: :"last-anchor") { "x" })

          assert_equal "", anchored.css('[data-slot="message-scroller-viewport"]').first["data-pending-scroll"]
        end

        def test_start_opens_where_the_browser_does_with_no_hold
          html = render_scroller(default_scroll_position: :start) { "x" }

          refute_includes html, "data-pending-scroll="
        end

        # The controller sets data-autoscrolling around every programmatic
        # scroll. Where a scrollbar takes room (Linux, Windows) the stable
        # gutter is held only for a scrollbar that has a width, so a rule
        # under the attribute that takes the width away reflows the rows;
        # the reflow is a resize, a resize pins the thread to the end, and
        # the pin sets the attribute again. What the attribute declares is
        # read from a real Tailwind build: a colour, and nothing that lays
        # out.
        def test_a_programmatic_scroll_hides_the_scrollbar_by_colour_and_keeps_its_gutter
          viewport = Nokogiri::HTML5.fragment(render_scroller { "x" }).at_css('[data-slot="message-scroller-viewport"]')
          classes = viewport["class"].split
          declared = declarations_under("[data-autoscrolling]", classes)

          assert_includes classes, "scrollbar-gutter-stable"
          assert_equal %w[scrollbar-color], declared.keys.grep_v(/\A--/),
                       "data-autoscrolling may repaint the scrollbar and nothing else: #{declared}"
          assert_equal %w[transparent], declared.values_at("--tw-scrollbar-thumb", "--tw-scrollbar-track").uniq
        end

        def test_aria_contract
          html = render_scroller { "x" }

          assert_match(/<div[^>]*role="region"[^>]*tabindex="0"/, html)
          assert_match(/<div[^>]*role="log"[^>]*aria-relevant="additions"/, html)
          assert_match(/<div[^>]*data-slot="message-scroller-spacer"[^>]*aria-hidden="true"[^>]*hidden/, html)
        end

        def test_content_is_a_stable_stream_target
          assert_includes render_scroller { "x" }, 'id="chat-messages"'
        end

        def test_content_id_names_the_stream_target_directly
          html = render_scroller(content_id: "messages") { "x" }

          assert_match(/<div[^>]*id="messages"[^>]*role="log"/, html)
          refute_includes html, "chat-messages"
        end

        def test_a_row_takes_a_dom_id_beside_its_message_id
          html = ApplicationController.renderer.render(
            inline: %(<%= poetry_message_scroller_item(id: 7, dom_id: "message_7") { "hi" } %>), layout: false
          )

          assert_match(/<div[^>]*id="message_7"/, html)
          assert_includes html, 'data-message-id="7"'
        end

        def test_a_row_being_written_is_marked_and_out_of_the_logs_hearing
          row = lambda do |arguments|
            Nokogiri::HTML5.fragment(ApplicationController.renderer.render(
                                       inline: %(<%= poetry_message_scroller_item(id: 7, #{arguments}) { "Two" } %>),
                                       layout: false
                                     )).at_css("[data-slot=message-scroller-item]")
          end
          writing = row.call("streaming: true")
          finished = row.call("streaming: false")

          assert_equal "off", writing["aria-live"]
          assert writing.key?("data-streaming")
          assert_nil writing["aria-busy"], "a stale aria-busy can hide a stopped reply from a screen reader"
          assert_nil finished["aria-live"]
          refute finished.key?("data-streaming")
          assert_equal "7", writing["data-message-id"]
        end

        def test_the_log_carries_the_controller_that_speaks_for_a_reply_being_written
          log = Nokogiri::HTML5.fragment(render_scroller { "x" }).at_css("[role=log]")

          assert_equal "poetry--core--reply-announcer", log["data-controller"]
          assert_equal "A reply is being written", log["data-poetry--core--reply-announcer-replying-value"]
          assert_equal "content", log["data-poetry--core--message-scroller-target"]
          assert_equal "additions", log["aria-relevant"]
        end

        def test_jump_button_is_a_poetry_button_wired_to_jump
          html = render_scroller { "x" }

          assert_includes html, 'data-action="poetry--core--message-scroller#jump"'
          assert_includes html, 'data-poetry--core--message-scroller-target="button"'
          assert_includes html, 'data-direction="end"'
          assert_includes html, 'data-active="false"'
          assert_includes html, 'aria-label="Scroll to latest messages"'
          refute_includes render_scroller(jump_button: false) { "x" }, "message-scroller-button"
        end

        def test_the_jump_button_carries_the_words_for_messages_that_come_below
          button = Nokogiri::HTML5.fragment(render_scroller { "x" }).at_css("[data-slot='message-scroller-button']")
          words = button.at_css("[data-slot='message-scroller-new']")

          assert_equal ["1 new message", "%{count} new messages", ""], # rubocop:disable Style/FormatStringToken
                       [words["data-one"], words["data-other"], words.text]
          assert_includes words["class"], "empty:hidden"
        end

        def test_all_values_flow_through_the_validated_builder
          html = render_scroller(default_scroll_position: :"last-anchor", track_visibility: true) { "x" }

          assert_includes html, 'data-poetry--core--message-scroller-default-scroll-position-value="last-anchor"'
          assert_includes html, 'data-poetry--core--message-scroller-track-visibility-value="true"'
        end

        private

        # Every declaration (property => value) the real Tailwind binary
        # gives the rules that select the attribute, out of the classes
        # alone, the way a host's build reads them from the safelist.
        def declarations_under(attribute, classes)
          require "open3"
          require "tmpdir"
          require "tailwindcss/ruby"

          Dir.mktmpdir("poetry-scroller-css") do |dir|
            File.write(File.join(dir, "classes.txt"), classes.join("\n"))
            File.write(File.join(dir, "entry.css"), %(@import "tailwindcss" source(none);\n@source "./classes.txt";\n))
            _out, err, status = Open3.capture3(Tailwindcss::Ruby.executable, "-i", "entry.css", "-o", "out.css",
                                               chdir: dir)

            assert_predicate status, :success?, "the classes failed to compile:\n#{err}"
            rules = File.read(File.join(dir, "out.css")).scan(/^[^{}\n]*#{Regexp.escape(attribute)}\s*\{([^{}]*)\}/)

            rules.flatten.flat_map { |body| body.scan(/^\s*([\w-]+):\s*([^;]+);/) }.to_h
          end
        end
      end
    end
  end
end
