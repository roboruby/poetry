# frozen_string_literal: true

module Poetry
  module Ui
    module ReorderableList
      # The ReorderableList preview: a whole list, one page of a longer
      # one (Top and Bottom on every row), rows with more in them, and the
      # same list with reordering off. The addresses are never sent here.
      class Preview < Poetry::Core::Preview::Base
        # The steps of a launch checklist, the rows of every example.
        STEPS = ["Write the announcement", "Record the demo", "Update the docs", "Tell the newsletter"].freeze

        def default
          render_component(label: "Launch checklist", class: "w-96") do |list|
            STEPS.each_with_index do |step, index|
              list.with_item(key: "step-#{index + 1}", url: "/steps/#{index + 1}", label: step) { step }
            end
          end
        end

        def paged
          render_component(label: "Launch checklist, page 2", paged: true, class: "w-96") do |list|
            STEPS.first(3).each_with_index do |step, index|
              list.with_item(key: "step-#{index + 11}", url: "/steps/#{index + 11}", label: step) { step }
            end
          end
        end

        def with_details
          render_component(label: "Launch checklist", class: "w-96") do |list|
            [["Write the announcement", "Grace"], ["Record the demo", "Linus"], ["Update the docs", "Margaret"]]
              .each_with_index do |(step, owner), index|
              list.with_item(key: "task-#{index + 1}", url: "/tasks/#{index + 1}", label: step) do
                safe_join([content_tag(:span, step, class: "block font-medium"),
                           content_tag(:span, owner, class: "block text-muted-foreground")])
              end
            end
          end
        end

        def read_only
          render_component(label: "Launch checklist", reorderable: false, class: "w-96") do |list|
            STEPS.each_with_index do |step, index|
              list.with_item(key: "step-#{index + 1}", label: step) { step }
            end
          end
        end
      end
    end
  end
end
