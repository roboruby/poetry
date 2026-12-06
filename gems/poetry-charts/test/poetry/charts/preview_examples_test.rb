# frozen_string_literal: true

require "test_helper"

module Poetry
  module Charts
    # Every preview example renders the component it shows: a docs page
    # never goes blank. What an example shows (its grid, axes, tooltip,
    # options and data) is for the pictures to judge (`rake test:visual`,
    # one baseline per example); this asks only that each draws its
    # component at all.
    class PreviewExamplesTest < ViewComponent::TestCase
      def test_every_example_renders_its_component
        previews = registry_previews

        assert_equal Dir[Poetry::Charts.root.join("app/components/poetry/charts/*/preview.rb")].size, previews.size,
                     "a preview the registry does not reach"

        blank = previews.flat_map do |name, preview|
          refute_empty preview.examples, "#{name} has no examples"
          preview.examples.reject { |example| renders?(preview, example, name) }.map { |example| "#{name}--#{example}" }
        end

        assert_empty blank, "examples that do not render their component"
      end

      private

      # Each registered component's preview, by the component's name.
      def registry_previews
        Poetry::Core::Registry.new(source_root: Poetry::Charts.root).components.filter_map do |component|
          preview = component.name.sub(/Component\z/, "Preview").safe_constantize
          [component.component_title, preview] if preview
        end
      end

      def renders?(preview, example, name)
        render_preview(example, from: preview)
        rendered_content.include?(%(data-component="#{name}"))
      end
    end
  end
end
