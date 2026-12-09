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
      end
    end
  end
end
