# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    # N9 W1 display statics: Avatar, Breadcrumb, Progress, Item - pure
    # markup, so the contract is the semantics + the a11y hooks.
    class DisplayStaticsTest < ViewComponent::TestCase
      # -- Avatar ---------------------------------------------------------------

      def test_avatar_layers_the_fallback_under_the_image
        html = render_inline(Avatar::Component.new(src: "/matt.jpg", label: "Matt Solt")) { "MS" }
        root = html.css('[data-slot="avatar"]').first

        assert_equal "img", root["role"]
        assert_equal "Matt Solt", root["aria-label"], "the accessible name lives on the root"
        fallback = root.css('[data-slot="avatar-fallback"]').first

        assert_equal "MS", fallback.text
        img = root.css("img").first

        assert_equal "", img["alt"], "alt is empty so a FAILED load paints nothing over the initials"
        assert_includes img["class"], "absolute", "the image covers the fallback (server-native layering)"
      end

      def test_avatar_without_src_is_just_the_fallback
        html = render_inline(Avatar::Component.new(label: "Ada Lovelace", size: :sm)) { "AL" }

        assert_empty html.css("img")
        assert_equal "sm", html.css('[data-slot="avatar"]').first["data-size"]
      end

      def test_avatar_without_a_label_is_decorative
        root = render_inline(Avatar::Component.new(src: "/x.jpg")) { "X" }.css('[data-slot="avatar"]').first

        assert_equal "true", root["aria-hidden"], "no name to announce - hidden, beside the visible name"
        assert_nil root["role"]
        assert_nil root["aria-label"]
        assert_equal "X", root.css('[data-slot="avatar-fallback"]').first.text, "the fallback still renders"
      end

      def test_avatar_requires_its_fallback
        assert_raises(ArgumentError) { render_inline(Avatar::Component.new(label: "X")) }
      end

      def test_avatar_badge_is_decorative
        html = render_inline(Avatar::Component.new(label: "Grace Hopper (online)")) do |avatar|
          avatar.with_badge { "" }
          "GH"
        end

        assert_equal "true", html.css('[data-slot="avatar-badge"]').first["aria-hidden"]
      end

      # -- Breadcrumb -----------------------------------------------------------

      def test_breadcrumb_is_a_labelled_nav_with_a_current_page
        html = render_inline(Breadcrumb::Component.new) do |crumb|
          crumb.with_item("Home", href: "/")
          crumb.with_item("Components", href: "/components")
          crumb.with_item("Breadcrumb")
        end

        nav = html.css("nav").first

        assert_equal "breadcrumb", nav["aria-label"]
        assert_equal 2, nav.css('a[data-slot="breadcrumb-link"]').length
        current = nav.css('[aria-current="page"]').first

        assert_equal "Breadcrumb", current.text
        assert_equal 2, nav.css('[data-slot="breadcrumb-separator"]').length, "separators between items only"
        assert(nav.css('[data-slot="breadcrumb-separator"]').all? { |li| li["aria-hidden"] == "true" })
      end

      def test_breadcrumb_ellipsis_announces_more_outside_the_hidden_glyph
        html = render_inline(Breadcrumb::Component.new) do |crumb|
          crumb.with_item("Home", href: "/")
          crumb.with_ellipsis
          crumb.with_item("Current")
        end

        ellipsis = html.css('[data-slot="breadcrumb-ellipsis"]').first

        assert_equal "true", ellipsis["aria-hidden"]
        sr_only = html.css("li span.sr-only").first

        assert_equal "More", sr_only.text
        assert_not_equal ellipsis, sr_only.parent, "the sr-only text must NOT sit inside the aria-hidden span"
      end

      def test_breadcrumb_requires_items
        assert_raises(ArgumentError) { render_inline(Breadcrumb::Component.new) }
      end

      def test_breadcrumb_custom_separator_replaces_the_chevron_in_every_gap
        html = render_inline(Breadcrumb::Component.new) do |crumb|
          crumb.with_separator(icon: :dot)
          crumb.with_item("Home", href: "/")
          crumb.with_item("Components", href: "/components")
          crumb.with_item("Breadcrumb")
        end

        separators = html.css('[data-slot="breadcrumb-separator"]')

        assert_equal 2, separators.length
        assert(separators.all? { |li| li.css("svg").any? })
        assert_empty html.css('[data-slot="breadcrumb-separator"] .cn-rtl-flip'),
                     "the RTL flip belongs to the default chevron only"
      end

      def test_breadcrumb_block_item_renders_caller_content_inside_the_li
        html = render_inline(Breadcrumb::Component.new) do |crumb|
          crumb.with_item("Home", href: "/")
          crumb.with_item { "<button type=\"button\">Components</button>".html_safe }
          crumb.with_item("Breadcrumb")
        end

        items = html.css('[data-slot="breadcrumb-item"]')

        assert_equal 3, items.length
        assert_equal 1, items[1].css("button").length, "the block content IS the item"
        assert_empty items[1].css('[data-slot="breadcrumb-link"], [data-slot="breadcrumb-page"]'),
                     "a block item carries neither link nor page semantics"
      end

      # -- Progress -------------------------------------------------------------

      def test_progress_announces_its_value_and_sizes_the_indicator
        html = render_inline(Progress::Component.new(value: 60, label: "Uploading photos"))
        root = html.css('[data-slot="progress"]').first

        assert_equal "progressbar", root["role"]
        assert_equal "60", root["aria-valuenow"]
        assert_equal "100", root["aria-valuemax"]
        assert_equal "Uploading photos", root["aria-label"]
        indicator = root.css('[data-slot="progress-indicator"]').first

        assert_includes indicator["style"], "width: 60"
        assert_empty indicator.children, "the bar is drawn by its width alone"
        assert_equal "60%", root.css('[data-slot="progress-value"]').first.text
      end

      def test_progress_scales_a_custom_max
        html = render_inline(Progress::Component.new(value: 3, max: 8, label: "Steps", show_value: false))

        assert_includes html.css('[data-slot="progress-indicator"]').first["style"], "width: 37.5"
        assert_empty html.css('[data-slot="progress-value"]')
      end

      def test_progress_keeps_its_name_when_the_caption_is_left_out
        html = render_inline(Progress::Component.new(value: 86, label: "Aurora progress", show_label: false))
        root = html.css('[data-slot="progress"]').first

        assert_equal "Aurora progress", root["aria-label"]
        assert_empty html.css('[data-slot="progress-label"]')
        assert_equal "86%", root.css('[data-slot="progress-value"]').first.text
      end

      def test_progress_colors_the_bar_by_state_and_takes_no_other_word
        default = render_inline(Progress::Component.new(value: 10, label: "Sync")).css('[data-slot="progress"]').first
        warning = render_inline(Progress::Component.new(value: 10, label: "Sync", variant: :warning))

        assert_equal "default", default["data-variant"]
        assert_equal "warning", warning.css('[data-slot="progress"]').first["data-variant"]
        assert_includes warning.css('[data-slot="progress-indicator"]').first["class"],
                        "group-data-[variant=warning]/progress:bg-warning"
        assert_raises(ArgumentError) { render_inline(Progress::Component.new(value: 10, label: "Sync", variant: :purple)) }
      end

      # An amount not known: the bar says so (data-indeterminate, no
      # aria-valuenow), prints no percent, and its indicator is the sliding
      # segment, not a width.
      def test_progress_without_a_known_amount_slides_and_announces_no_value
        root = render_inline(Progress::Component.new(indeterminate: true, label: "Connecting"))
               .css('[data-slot="progress"]').first
        indicator = root.css('[data-slot="progress-indicator"]').first

        assert_equal "", root["data-indeterminate"]
        assert_nil root["aria-valuenow"]
        assert_nil root["aria-valuetext"]
        assert_equal %w[0 100 Connecting], [root["aria-valuemin"], root["aria-valuemax"], root["aria-label"]]
        assert_empty root.css('[data-slot="progress-value"]'), "no amount, no readout"
        assert_empty indicator.inner_html, "the segment is drawn, it carries no text"
        assert_nil indicator["style"]
        %w[absolute start-full w-2/5 animate-in slide-in-from-left-[350%] rtl:slide-in-from-right-[350%]
           repeat-infinite motion-reduce:start-[30%] motion-reduce:animate-pulse].each do |token|
          assert_includes indicator["class"].split, token
        end
      end

      # The segment stands and pulses for a person who asked for reduced
      # motion, however they asked: by the system's setting, or in an app
      # that says data-motion="reduce" on its page. A bar with a known
      # amount has neither class.
      def test_an_indeterminate_bar_pulses_in_place_under_either_way_of_asking_for_less_motion
        indicator = lambda do |**options|
          render_inline(Progress::Component.new(label: "Sync", **options))
            .css('[data-slot="progress-indicator"]').first["class"].split
        end
        still = %w[motion-reduce:start-[30%] motion-reduce:animate-pulse in-data-[motion=reduce]:start-[30%]
                   in-data-[motion=reduce]:animate-pulse]

        assert_empty still - indicator.call(indeterminate: true)
        assert_equal still, still - indicator.call(value: 40)
      end

      # A value past either end is held to it, in aria and on the bar.
      def test_progress_holds_a_value_past_its_ends
        over = render_inline(Progress::Component.new(value: 150, label: "Sync")).css('[data-slot="progress"]').first
        under = render_inline(Progress::Component.new(value: -5, label: "Sync")).css('[data-slot="progress"]').first

        assert_equal %w[100 100%], [over["aria-valuenow"], over.css('[data-slot="progress-value"]').first.text]
        assert_includes over.css('[data-slot="progress-indicator"]').first["style"], "width: 100%"
        assert_equal %w[0 0%], [under["aria-valuenow"], under.css('[data-slot="progress-value"]').first.text]
      end

      # indeterminate: true wins over a value: given beside it.
      def test_progress_indeterminate_sets_a_given_value_aside
        root = render_inline(Progress::Component.new(value: 40, indeterminate: true, label: "Sync"))
               .css('[data-slot="progress"]').first

        assert_nil root["aria-valuenow"]
        assert_nil root.css('[data-slot="progress-indicator"]').first["style"]
        refute_includes root.text, "40%"
      end

      # A determinate bar wears none of it.
      def test_progress_with_an_amount_wears_nothing_of_the_indeterminate_bar
        root = render_inline(Progress::Component.new(value: 40, label: "Sync")).css('[data-slot="progress"]').first
        classes = root.css('[data-slot="progress-indicator"]').first["class"].split

        refute root.key?("data-indeterminate")
        assert_empty classes & %w[absolute start-full animate-in]
      end

      def test_progress_requires_an_amount_or_the_indeterminate_state
        error = assert_raises(ArgumentError) { render_inline(Progress::Component.new(label: "Sync")) }

        assert_equal "Progress requires value: (or indeterminate: true when the amount is not known)", error.message
        assert_equal "Sync", render_inline(Progress::Component.new(label: "Sync", indeterminate: true))
          .css('[data-slot="progress"]').first["aria-label"]
      end

      # The static check holds a call to the same rule: an amount, or the
      # indeterminate state.
      def test_poetry_check_asks_a_progress_for_an_amount_or_the_indeterminate_state
        catalog = Poetry::Core::Check::Catalog.from_registry(Poetry::Ui.root)
        rules = lambda do |erb|
          Poetry::Core::Check.lint(erb, catalog: catalog).select { |finding| finding.severity == :error }.map(&:rule)
        end

        assert_equal ["requires-any"], rules.call(%(<%= poetry_progress(label: "Sync") %>))
        assert_empty rules.call(%(<%= poetry_progress(label: "Sync", indeterminate: true) %>))
        assert_empty rules.call(%(<%= poetry_progress(label: "Sync", value: 40) %>))
      end

      # value_text: is the readout and the bar's aria-valuetext; the value
      # still rides aria-valuenow. Hidden, the readout keeps its words for
      # assistive technology; blank, it is no text at all.
      def test_progress_words_its_readout_with_value_text
        root = render_inline(Progress::Component.new(value: 3, max: 8, label: "Files", value_text: "3 of 8 files"))
               .css('[data-slot="progress"]').first

        assert_equal "3 of 8 files", root.css('[data-slot="progress-value"]').first.text
        assert_equal ["3", "3 of 8 files"], [root["aria-valuenow"], root["aria-valuetext"]]
        hidden = render_inline(Progress::Component.new(value: 3, max: 8, label: "Files", value_text: "3 of 8 files",
                                                       show_value: false)).css('[data-slot="progress"]').first

        assert_empty hidden.css('[data-slot="progress-value"]')
        assert_equal "3 of 8 files", hidden["aria-valuetext"]
        blank = render_inline(Progress::Component.new(value: 3, max: 8, label: "Files", value_text: " "))
                .css('[data-slot="progress"]').first

        assert_equal "38%", blank.css('[data-slot="progress-value"]').first.text
        refute blank.key?("aria-valuetext")
      end

      # An indeterminate bar has no percent to print, but prints its words.
      def test_progress_indeterminate_prints_its_value_text
        root = render_inline(Progress::Component.new(indeterminate: true, label: "Unpacking", value_text: "Preparing"))
               .css('[data-slot="progress"]').first

        assert_equal "Preparing", root.css('[data-slot="progress-value"]').first.text
        assert_equal "Preparing", root["aria-valuetext"]
      end

      # The previews the docs and the pictures read show what they are
      # named for: a bar with no amount, and a readout in words.
      def test_progress_previews_show_the_sliding_bar_and_the_worded_readout
        sliding = render_preview(:indeterminate, from: Progress::Preview).css('[data-slot="progress"]').first

        assert_equal "", sliding["data-indeterminate"]
        assert_nil sliding["aria-valuenow"]

        worded = render_preview(:value_text, from: Progress::Preview).css('[data-slot="progress"]').first

        assert_equal ["3", "8", "3 of 8 files"],
                     [worded["aria-valuenow"], worded["aria-valuemax"], worded["aria-valuetext"]]
        assert_equal "3 of 8 files", worded.css('[data-slot="progress-value"]').first.text
      end

      # -- Sparkline ------------------------------------------------------------

      def test_sparkline_draws_one_point_per_value_scaled_to_the_series_own_range
        html = render_inline(Sparkline::Component.new(values: [12, 14, 13, 18], label: "Velocity over four sprints"))
        root = html.css('[data-slot="sparkline"]').first
        points = root.css('[data-slot="sparkline-line"]').first["points"].split.map do |pair|
          pair.split(",").map(&:to_f)
        end

        assert_equal %w[svg img], [root.name, root["role"]]
        assert_equal "Velocity over four sprints", root["aria-label"]
        assert_nil root["aria-hidden"]
        assert_equal "0 0 100 32", root["viewBox"]
        assert_equal [[2.0, 30.0], [34.0, 20.67], [66.0, 25.33], [98.0, 2.0]], points,
                     "lowest at the floor, highest at the top"
        assert_empty root.css('[data-slot="sparkline-area"]')
      end

      def test_sparkline_without_a_name_is_decorative_and_takes_a_state_and_an_area
        html = render_inline(Sparkline::Component.new(values: [10, 9, 7], variant: :success, area: true))
        root = html.css('[data-slot="sparkline"]').first

        assert_equal "true", root["aria-hidden"]
        assert_nil root["role"]
        assert_equal "success", root["data-variant"]
        assert_includes root.css('[data-slot="sparkline-area"]').first["points"], "98.0,32 2.0,32", "down to the floor"
      end

      def test_sparkline_draws_a_level_line_for_a_series_that_never_moves_and_refuses_what_is_not_a_series
        html = render_inline(Sparkline::Component.new(values: [3, 3, 3]))

        assert_equal "2.0,16.0 50.0,16.0 98.0,16.0", html.css('[data-slot="sparkline-line"]').first["points"]
        assert_raises(ArgumentError) { render_inline(Sparkline::Component.new(values: [3])) }
        assert_raises(ArgumentError) { render_inline(Sparkline::Component.new(values: [3, "many"])) }
        assert_raises(ArgumentError) { render_inline(Sparkline::Component.new(values: [3, 4], variant: :purple)) }
      end

      def test_progress_requires_a_label
        assert_raises(ArgumentError) { render_inline(Progress::Component.new(value: 10)) }
      end

      # A blank label names nothing, and a bar needs room to fill.
      def test_progress_refuses_a_blank_label_and_a_max_below_one_by_name
        blank = assert_raises(ArgumentError) { render_inline(Progress::Component.new(value: 10, label: " ")) }
        empty = assert_raises(ArgumentError) { render_inline(Progress::Component.new(value: 0, label: "Sync", max: 0)) }

        assert_equal "Progress requires label: (the progressbar's accessible name)", blank.message
        assert_equal "Progress max: must be positive", empty.message
      end

      # -- Item -----------------------------------------------------------------

      def test_item_composes_media_content_and_actions
        html = render_inline(Item::Component.new(variant: :outline, media_variant: :icon)) do |item|
          item.with_media { "✓" }
          item.with_title { "Verified" }
          item.with_description { "Your profile has been verified." }
          item.with_actions { "View" }
        end

        root = html.css('[data-slot="item"]').first

        assert_equal "outline", root["data-variant"]
        assert_equal "icon", root.css('[data-slot="item-media"]').first["data-variant"]
        assert_equal "Verified", root.css('[data-slot="item-title"]').first.text
        description = root.css('[data-slot="item-description"]').first

        assert_equal "p", description.name, "the description is a real paragraph"
        assert_predicate root.css('[data-slot="item-actions"]'), :any?
      end

      def test_item_renders_as_a_link_row_when_asked
        html = render_inline(Item::Component.new(tag: :a, href: "/setting")) do |item|
          item.with_title { "Settings" }
        end

        root = html.css('a[data-slot="item"]').first

        assert_equal "/setting", root["href"]
      end

      # The center column holds a title, a description or loose content,
      # any one of them alone, and is left out when there is none.
      def test_item_keeps_its_center_column_for_any_one_of_its_three_parts
        title = render_inline(Item::Component.new) { |item| item.with_title { "Verified" } }
        description = render_inline(Item::Component.new) { |item| item.with_description { "Checked today." } }
        loose = render_inline(Item::Component.new.with_content("Loose"))
        media = render_inline(Item::Component.new) { |item| item.with_media { "✓" } }

        assert_equal "Verified", title.css('[data-slot="item-content"]').text.strip
        assert_equal "Checked today.", description.css('[data-slot="item-content"]').text.strip
        assert_equal "Loose", loose.css('[data-slot="item-content"]').text.strip
        assert_empty media.css('[data-slot="item-content"]')
      end

      # -- Timeline --------------------------------------------------------------

      def test_timeline_is_an_ordered_list_with_progress_and_optional_parts
        html = render_inline(Timeline::Component.new) do |timeline|
          timeline.with_item(title: "Order placed", time: "Mar 15", completed: true) do
            "Payment authorized."
          end
          timeline.with_item(title: "Shipped")
        end
        root = html.css('ol[data-slot="timeline"]').first

        assert_equal "vertical", root["data-orientation"]
        items = root.css('li[data-slot="timeline-item"]')

        assert_equal 2, items.length
        assert items.first.key?("data-completed"), "completed: marks the item"
        refute items.last.key?("data-completed")
        assert_equal "Mar 15", items.first.css('time[data-slot="timeline-time"]').first.text
        assert_equal "Payment authorized.",
                     items.first.css('[data-slot="timeline-content"]').first.text
        assert_empty items.last.css("time"), "no time: renders no <time>"
        assert_empty items.last.css('[data-slot="timeline-content"]'),
                     "no block renders no content part"
      end

      def test_timeline_indicator_and_rail_stay_decorative
        html = render_inline(Timeline::Component.new) do |timeline|
          timeline.with_item(title: "Created", icon: :"git-branch")
        end
        indicator = html.css('[data-slot="timeline-indicator"]').first
        separator = html.css('[data-slot="timeline-separator"]').first

        assert_equal "true", indicator["aria-hidden"]
        assert_equal "true", separator["aria-hidden"]
        assert_predicate indicator.css("svg"), :any?, "icon: renders the glyph in the indicator"
      end

      def test_timeline_requires_an_item_and_flips_orientation
        assert_raises(ArgumentError) { render_inline(Timeline::Component.new) }

        html = render_inline(Timeline::Component.new(orientation: :horizontal)) do |timeline|
          timeline.with_item(title: "Step")
        end

        assert_equal "horizontal", html.css('[data-slot="timeline"]').first["data-orientation"]
      end

      def test_avatar_without_a_badge_has_no_badge_part
        html = render_inline(Avatar::Component.new(label: "Ana")) { "AD" }

        assert_nil html.at_css('[data-slot="avatar-badge"]')
      end

      # Two values are a series, and a blank label names nothing.
      def test_sparkline_takes_two_values_and_a_blank_label_names_nothing
        root = render_inline(Sparkline::Component.new(values: [1, 2], label: "")).at_css('[data-slot="sparkline"]')

        %w[role aria-label].each { |name| refute root.key?(name), name }
        assert_equal "true", root["aria-hidden"]
      end

      # The area closes along the floor, from under the line's last point
      # back to under its first.
      def test_sparkline_area_closes_along_the_floor_under_the_line
        html = render_inline(Sparkline::Component.new(values: [1, 3, 2], area: true))
        line = html.at_css('[data-slot="sparkline-line"]')["points"].split
        under = [line.last, line.first].map { |point| "#{point.split(",").first},#{Sparkline::Component::HEIGHT}" }
        expected = (line + under).join(" ")

        assert_equal expected, html.at_css('[data-slot="sparkline-area"]')["points"]
      end

      def test_timeline_dot_and_rail_are_empty
        html = render_inline(Timeline::Component.new) { |timeline| timeline.with_item(title: "Shipped") }
        parts = %w[timeline-indicator timeline-separator].map { |slot| html.at_css(%([data-slot="#{slot}"])) }

        assert_equal ["", ""], parts.map(&:text)
      end
    end
  end
end
