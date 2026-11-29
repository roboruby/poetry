# frozen_string_literal: true

require "test_helper"

class TokenPullTest < Minitest::Test
  ORANGE = { "r" => 0.761, "g" => 0.255, "b" => 0.047, "a" => 1.0 }.freeze # #c2410c
  NEAR_WHITE = { "r" => 0.96, "g" => 0.96, "b" => 0.96, "a" => 1.0 }.freeze

  def color(name, light:, base: :css, css: nil, derived: false)
    css ||= { "light" => "oklch(0.205 0 0)", "dark" => "oklch(0.922 0 0)" }
    base = { "light" => Poetry::Figma::Color.parse(css["light"]) } if base == :css
    { "id" => "color/#{name}", "name" => name, "collection" => "poetry/color", "type" => "COLOR",
      "derived" => derived, "values" => { "light" => light }, "aliases" => {}, "base" => base, "css" => css }
  end

  def size(name, now, was)
    { "id" => "size/#{name}", "name" => name, "collection" => "poetry/size", "type" => "FLOAT",
      "derived" => name != "radius", "values" => { "default" => now }, "aliases" => {},
      "base" => { "default" => was }, "css" => nil }
  end

  def state(*variables, strays: [])
    { "library" => "default·light", "variables" => variables, "strays" => strays }
  end

  def edited
    state(
      color("primary", light: ORANGE),
      color("background", light: Poetry::Figma::Color.parse("oklch(1 0 0)"), css: { "light" => "oklch(1 0 0)" }),
      color("success-strong", light: ORANGE, derived: true),
      # A file from before bases were kept: compared with the CSS it was made from.
      color("muted", light: NEAR_WHITE, base: nil, css: { "light" => "oklch(0.97 0 0)" }),
      size("radius", 6.0, 10.0),
      size("radius-md", 4.0, 8.0),
      size("spacing/4", 12.0, 16.0),
      strays: [{ "name" => "brand-accent", "collection" => "Poetry color" }]
    )
  end

  def test_sorts_the_files_edits_by_what_a_pull_can_do_with_them
    statuses = Poetry::Figma::TokenPull.new(edited).changes.to_h { |change| [change.name, change.status] }

    assert_equal({ "primary" => :import, "success-strong" => :derived, "radius" => :import, "radius-md" => :derived,
                   "spacing/4" => :derived, "brand-accent" => :new }, statuses.except("muted"))
    # #f5f5f5 against oklch(0.97 0 0) (#f5f5f5 too): the same within rounding, so no edit.
    refute statuses.key?("muted")
  end

  def test_names_the_token_to_change_for_a_derived_one
    notes = Poetry::Figma::TokenPull.new(edited).changes.to_h { |change| [change.name, change.note] }

    assert_equal "change success", notes["success-strong"]
    assert_equal "change radius", notes["radius-md"]
    assert_equal "change spacing", notes["spacing/4"]
  end

  def test_writes_the_edits_in_poetrys_token_format_for_the_importer
    tokens = Poetry::Figma::TokenPull.new(edited).tokens
    doc = Poetry::Core::TokenImport.figma(tokens)

    assert_equal %w[primary], tokens.dig("color", "light").keys
    assert_equal "oklch", tokens.dig("color", "light", "primary", "$value", "colorSpace")
    assert_equal "0.375rem", doc["radius"]
    rgb = doc.dig("colors", "light", "primary").srgb

    assert(rgb.zip(ORANGE.values_at("r", "g", "b")).all? { |got, want| (got - want).abs < 2.0 / 255 })
  end

  def test_carries_the_hosts_overrides_over_in_both_modes
    host = ":root {\n  --accent: oklch(0.6 0.1 200);\n}\n\n.dark {\n  --primary: oklch(0.7 0.1 30);\n}\n"
    tokens = Poetry::Figma::TokenPull.new(edited, host_css: host).tokens

    assert_equal %w[accent primary], tokens.dig("color", "light").keys
    assert_equal [0.7, 0.1, 30.0], tokens.dig("color", "dark", "primary", "$value", "components")
  end

  def test_keeps_the_hosts_value_when_code_and_file_both_changed_a_token
    host = ":root {\n  --primary: oklch(0.5 0.2 260);\n}\n"
    pull = Poetry::Figma::TokenPull.new(edited, host_css: host)
    primary = pull.changes.find { |change| change.name == "primary" }

    assert_equal :conflict, primary.status
    assert_equal "the host has oklch(0.5 0.2 260)", primary.note
    assert_equal [0.5, 0.2, 260.0], pull.tokens.dig("color", "light", "primary", "$value", "components")
    assert_equal :import, Poetry::Figma::TokenPull.new(edited, host_css: host, force: true)
                                                  .changes.find { |change| change.name == "primary" }.status
  end

  def test_code_and_file_changing_a_token_to_the_same_color_agree
    host = ":root {\n  --primary: oklch(0.553 0.174 38.402);\n}\n"
    primary = Poetry::Figma::TokenPull.new(edited, host_css: host).changes.find { |change| change.name == "primary" }

    assert_equal :import, primary.status
  end

  def test_reports_what_the_aa_gate_will_drop_before_anything_is_written
    failing = state(color("primary", light: NEAR_WHITE))
    report = Poetry::Figma::TokenPull.new(failing).report("tmp/figma-tokens.json")

    assert_includes report, "FAILED - dropped"
    assert_includes report, "nearest passing"
    assert_includes report, 'bin/rails "poetry:figma:import[tmp/figma-tokens.json]"'
  end

  def test_a_file_in_step_with_the_code_has_nothing_to_pull
    pull = Poetry::Figma::TokenPull.new(state(color("primary", light: Poetry::Figma::Color.parse("oklch(0.205 0 0)"))))

    assert_empty pull.changes
    assert_equal({ "light" => {}, "dark" => {} }, pull.tokens["color"])
  end
end
