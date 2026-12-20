# frozen_string_literal: true

require "test_helper"
require "rake"

class Poetry::Docs::ThemeBuilderTest < ActiveSupport::TestCase
  Builder = Poetry::Docs::ThemeBuilder
  Palette = Poetry::Docs::ThemePalette

  test "the CSS is byte for byte what bin/rails poetry:design:import writes for the theme's DESIGN.md" do
    [ {}, { "primary" => "blue", "neutral" => "zinc", "radius" => "0.5rem", "base" => "vega" },
     { "color" => "#ffe600", "keep" => "1" }, { "neutral" => "stone", "radius" => "0rem" } ].each do |choices|
      builder = Builder.from_params(choices)

      assert_equal builder.css, imported_css(builder), choices.inspect
    end
  end

  test "a theme's address round-trips, naming only what differs from the shipped tokens" do
    [ {}, { "primary" => "rose" }, { "base" => "lyra", "neutral" => "mauve", "radius" => "1rem", "keep" => "1" },
     { "color" => "oklch(0.55 0.2 260)" }, { "primary" => "custom", "color" => "#2f5d50" } ].each do |choices|
      builder = Builder.from_params(choices)
      again = Builder.from_params(builder.query)

      assert_equal builder.query, again.query, choices.inspect
      assert_equal builder.css, again.css, choices.inspect
    end
    assert_empty Builder.from_params({}).query
    assert_equal({ "color" => "#2f5d50" }, Builder.from_params("primary" => "custom", "color" => "#2f5d50").query)
  end

  test "every preset palette passes the import's gate, and says what it moved to get there" do
    (Palette::NEUTRALS.product(Builder::PRIMARIES - [ "custom" ])).each do |neutral, primary|
      builder = Builder.from_params("neutral" => neutral, "primary" => primary)

      assert_empty builder.failing, "#{neutral}/#{primary}"
      assert_empty builder.plan.dropped, "#{neutral}/#{primary}: the import dropped what the builder offered"
      builder.adjustments.each do |move|
        assert_operator move.ratio, :>=, 4.5, "#{neutral}/#{primary}: #{move}"
      end
    end
  end

  test "the shipped choices change nothing and move nothing" do
    builder = Builder.from_params({})
    shipped = Poetry::Core::Tokens.load

    assert_predicate builder, :default?
    assert_empty builder.adjustments
    builder.colors.each do |mode, roles|
      roles.each { |name, color| assert_equal shipped.color(mode, name).css, color.css, "#{mode} #{name}" }
    end
  end

  test "a color under the floor moves unless kept, and kept it ships through a forced import" do
    moved = Builder.from_params("neutral" => "zinc")
    kept = Builder.from_params("neutral" => "zinc", "keep" => "1")

    assert_equal [ "light muted-foreground" ], moved.adjustments.map { |move| "#{move.mode} #{move.role}" }
    assert_empty moved.failing
    assert_equal [ "[light] muted-foreground on muted" ],
                 kept.failing.map { |result| result.to_s[/\A\[\w+\] [\w-]+ on [\w-]+/] }
    assert kept.failing.all?(&:shipped)
    assert_equal %(POETRY_DESIGN_FORCE=1 bin/rails "poetry:design:import[theme.DESIGN.md]"), kept.import_command
    assert_equal %(bin/rails "poetry:design:import[theme.DESIGN.md]"), moved.import_command
  end

  test "the app's own color becomes the primary, with text that reads on it" do
    builder = Builder.from_params("primary" => "custom", "color" => "#ff5a1f")
    orange = Poetry::Core::Tokens::Color.parse("#ff5a1f")

    assert_predicate builder, :custom?
    %w[light dark].each do |mode|
      assert_equal orange.css, builder.colors[mode]["primary"].css
      assert_operator builder.colors[mode]["primary-foreground"].contrast_ratio(orange), :>=, 4.5
    end
  end

  test "a choice it does not know falls back to its default and says so" do
    builder = Builder.from_params("base" => "neon", "radius" => "3px", "primary" => "custom", "color" => "nope")

    assert_equal [ "default", "0.625rem", "neutral" ], [ builder.base, builder.radius, builder.primary ]
    refute_predicate builder, :custom?
    assert_equal 3, builder.errors.size
    assert_match(/color: "nope" is not an opaque hex/, builder.errors.last)
    assert_match(/needs a hex/, Builder.from_params("primary" => "custom").errors.first)
    assert_match(/not an opaque/, Builder.from_params("color" => "oklch(0.5 0.1 200 / 50%)").errors.first)
  end

  test "the DESIGN.md names the theme, its radius and contrast measured on its own colors" do
    doc = Poetry::Core::DesignMd.parse(Builder.from_params("primary" => "blue", "radius" => "0.5rem",
                                                           "base" => "nova").design_md)

    assert_equal "nova", doc["theme"]
    assert_equal "0.5rem", doc["radius"]
    assert_equal Palette::COLORS.dig("blue", "600"), doc.dig("colors", "light", "primary").css
    assert(doc.dig("contrast", "under_aaa").any? { |line| line.start_with?("[light] primary-foreground on primary") })
  end

  test "the palette is Tailwind's, every family at every step" do
    assert_equal 26, Palette::COLORS.size
    Palette::COLORS.each_value do |steps|
      assert_equal %w[50 100 200 300 400 500 600 700 800 900 950], steps.keys
      steps.each_value { |css| assert Poetry::Core::Tokens::Color.parse(css), css }
    end
  end

  test "the preview CSS is the import's CSS scoped to the preview" do
    builder = Builder.from_params("primary" => "violet")

    assert_includes builder.preview_css, "[data-theme-preview] {\n  --radius: 0.625rem;"
    assert_includes builder.preview_css, ".dark [data-theme-preview] {\n"
    refute_match(/^:root|^\.dark \{/, builder.preview_css)
    assert_equal builder.css.lines.size, builder.preview_css.lines.size
  end

  private

  # The overrides file the import task writes for the builder's DESIGN.md,
  # run against a scratch app root.
  def imported_css(builder)
    Dir.mktmpdir do |dir|
      root = Pathname.new(dir)
      root.join("app/assets/tailwind/poetry").mkpath
      source = root.join(Builder::SOURCE)
      source.write(builder.design_md)
      run_import(root, source, force: builder.keep)
      root.join("app/assets/tailwind/poetry/design-overrides.css").read
    end
  end

  def run_import(root, source, force:)
    original = Rails.method(:root)
    Rails.define_singleton_method(:root) { root }
    ENV["POETRY_DESIGN_FORCE"] = ("1" if force)
    capture_io do
      Rake.with_application do |rake|
        rake.define_task(Rake::Task, :environment)
        load Poetry::Ui.root.join("lib/tasks/poetry/design.rake").to_s
        rake["poetry:design:import"].invoke(source.to_s)
      end
    end
  ensure
    ENV.delete("POETRY_DESIGN_FORCE")
    Rails.define_singleton_method(:root, original)
  end
end
