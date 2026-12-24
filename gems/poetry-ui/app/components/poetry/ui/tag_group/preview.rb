# frozen_string_literal: true

module Poetry
  module Ui
    module TagGroup
      class Preview < Poetry::Core::Preview::Base
        def default
          render_component(label: "Topics") do |group|
            group.with_tag(value: "rails") { "Rails" }
            group.with_tag(value: "hotwire") { "Hotwire" }
            group.with_tag(value: "ruby") { "Ruby" }
          end
        end

        # Form mode: one hidden topics[] input per tag submits; removing a
        # tag removes its input.
        def as_form_value
          render_component(name: "post[topics]", label: "Topics") do |group|
            group.with_tag(value: "news") { "News" }
            group.with_tag(value: "release") { "Release" }
          end
        end

        def with_disabled
          render_component(label: "Filters") do |group|
            group.with_tag(value: "status") { "Status: open" }
            group.with_tag(value: "locked", disabled: true) { "Locked" }
            group.with_tag(value: "assignee") { "Assignee: me" }
          end
        end

        # removable: false - display-only chips keep grid navigation but
        # no removal affordance.
        def without_removal
          render_component(label: "Capabilities") do |group|
            group.with_tag(value: "read", removable: false) { "Read" }
            group.with_tag(value: "write", removable: false) { "Write" }
          end
        end

        # href: link tags - each tag's text is its link, and Enter on the
        # focused tag follows it.
        def link_tags
          render_component(label: "Topics") do |group|
            group.with_tag(value: "rails", label: "Rails", href: "#rails")
            group.with_tag(value: "hotwire", label: "Hotwire", href: "#hotwire")
            group.with_tag(value: "ruby", label: "Ruby", href: "#ruby")
          end
        end

        # with_empty: what the group shows while it holds no tag, and again
        # when the last one is removed.
        def empty_state
          render_component(label: "Topics") do |group|
            group.with_empty { "No topics yet." }
          end
        end

        # selection_mode: :single - a click, Space or Enter selects one
        # tag in place of the last, and a second press clears it. The
        # page reads the choice from poetry:tag-group:selection-change.
        def single_selection
          render_component(label: "Size", selection_mode: :single, selected: "m") do |group|
            group.with_tag(value: "s", label: "Small", removable: false)
            group.with_tag(value: "m", label: "Medium", removable: false)
            group.with_tag(value: "l", label: "Large", removable: false)
          end
        end

        # selection_mode: :multiple - each tag toggles on its own. A
        # disabled tag cannot be toggled: Locked stays selected.
        def multiple_selection
          render_component(label: "Status", selection_mode: :multiple, selected: %w[open locked]) do |group|
            group.with_tag(value: "open", label: "Open", removable: false)
            group.with_tag(value: "mine", label: "Assigned to me", removable: false)
            group.with_tag(value: "review", label: "In review", removable: false)
            group.with_tag(value: "locked", label: "Locked", removable: false, disabled: true)
          end
        end

        # selection_name: posts the selected tags through one hidden
        # checkbox each (cc[]), beside name:, which posts the tags present
        # (to[]). Nothing posts as cc[] while no tag is selected.
        def selection_as_form_value
          render_component(label: "Recipients", name: "to", selection_mode: :multiple, selected: %w[grace],
                           selection_name: "cc") do |group|
            group.with_tag(value: "ada", label: "Ada")
            group.with_tag(value: "grace", label: "Grace")
            group.with_tag(value: "joan", label: "Joan")
          end
        end
      end
    end
  end
end
