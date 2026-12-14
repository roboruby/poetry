# frozen_string_literal: true

require "test_helper"

# TokenPull: a designer's token edits read back from a file, sorted by what a pull can do with each, the token
# file it writes for the importer and the report of it all.
class TokenPullTest < Minitest::Test
  ORANGE = { "r" => 0.761, "g" => 0.255, "b" => 0.047, "a" => 1.0 }.freeze # #c2410c
  NEAR_WHITE = { "r" => 0.96, "g" => 0.96, "b" => 0.96, "a" => 1.0 }.freeze

  def color(name, light:, base: :css, css: nil, derived: false, aliases: {}, mode: "light")
    css ||= { "light" => "oklch(0.205 0 0)", "dark" => "oklch(0.922 0 0)" }
    base = { mode => Poetry::Figma::Color.parse(css["light"]) } if base == :css
    { "id" => "color/#{name}", "name" => name, "collection" => "poetry/color", "type" => "COLOR",
      "derived" => derived, "values" => { mode => light }, "aliases" => aliases, "base" => base, "css" => css }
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

  # --- the report, line by line ------------------------------------------------------------

  def everything
    state(
      color("primary", light: ORANGE.merge("a" => 0.5)),
      color("muted", light: ORANGE, base: nil),
      color("secondary", light: ORANGE),
      color("success-strong", light: ORANGE, derived: true),
      color("accent", light: nil, aliases: { "light" => "Other/blue" }),
      color("card", light: ORANGE, mode: "sepia"),
      color("chart-1", light: ORANGE, base: nil, css: {}),
      size("radius", 6.0, 10.0),
      size("radius-md", 4.0, 8.0),
      strays: [{ "name" => "brand-accent", "collection" => "Poetry color" }]
    )
  end

  # The host overrides two tokens the file leaves alone, each failing its pair, and one the file changed too.
  HOST = ":root {\n  --secondary: oklch(0.5 0.2 260);\n  --card: oklch(0.3 0 0);\n}\n\n" \
         ".dark {\n  --primary: oklch(0.7 0.1 30);\n}\n"

  def test_the_report_lists_each_edit_under_what_the_pull_does_with_it
    report = Poetry::Figma::TokenPull.new(everything, host_css: HOST).report("tmp/figma-tokens.json")

    assert_equal <<~TEXT.chomp, report
      From default·light: 3 edits to import.
        primary (light): #171717 -> #c2410c at 50%
        muted (light): #171717 -> #c2410c
        radius: 10px -> 6px
      Derived in Poetry, not imported (change the token named instead):
        success-strong (light): #171717 -> #c2410c (change success)
        radius-md: 8px -> 4px (change radius)
      Changed in code and in the file since Poetry last wrote them (the host's override kept; --force takes the file's):
        secondary (light): #171717 -> #c2410c (the host has oklch(0.5 0.2 260))
      In a mode Poetry does not have:
        card (sepia): #171717 -> #c2410c
      Not readable here:
        accent (light): #171717 -> nothing (an alias to Other/blue)
      New variables in Poetry's collections (not Poetry tokens; add them in code or remove them):
        brand-accent (in Poetry color)
      1 variable has no base yet; apply the plan once to record it.
      Carried over from the host's design-overrides.css: 3 values.
      The importer's AA check: 1 of 2 pairs these edits touch pass.
        [light] muted-foreground on muted: 1.04:1 (AA needs >= 4.5) FAILED - dropped
        dropped muted (light): fails AA in the muted-foreground on muted pair (1.04:1)

      Wrote tmp/figma-tokens.json. To import it: bin/rails "poetry:figma:import[tmp/figma-tokens.json]"
    TEXT
  end

  def test_the_report_warns_of_lines_too_faint_to_see
    white = Poetry::Figma::Color.parse("oklch(1 0 0)")
    report = Poetry::Figma::TokenPull.new(state(color("border", light: white)).merge("library" => "")).report("x.json")

    assert_equal <<~TEXT.chomp, report
      From the file: 1 edit to import.
        border (light): #171717 -> #ffffff
      The importer's AA check: 0 of 0 pairs these edits touch pass.
        [light] border on background: 1.00:1 (visible needs >= 1.15); nearest visible: --border: oklch(0.95 0 0)
        [light] border on card: 1.00:1 (visible needs >= 1.15); nearest visible: --border: oklch(0.95 0 0)
        [light] border on popover: 1.00:1 (visible needs >= 1.15); nearest visible: --border: oklch(0.95 0 0)

      Wrote x.json. To import it: bin/rails "poetry:figma:import[x.json]"
    TEXT
  end

  def test_a_report_with_nothing_to_import_says_so_and_no_more
    unchanged = color("primary", light: Poetry::Figma::Color.parse("oklch(0.205 0 0)"))
    text = "From the file: 0 edits to import.\n\nWrote x.json. To import it: bin/rails \"poetry:figma:import[x.json]\""

    assert_equal text, Poetry::Figma::TokenPull.new(state(unchanged).merge("library" => "")).report("x.json")
    assert_equal text, Poetry::Figma::TokenPull.new(state(unchanged).except("library")).report("x.json")
    assert_equal "From default·light: 0 edits to import.",
                 Poetry::Figma::TokenPull.new(state(unchanged)).report("x.json").lines.first.chomp
  end

  def test_the_report_counts_the_hosts_radius_among_what_it_carries
    carried = lambda do |host|
      report = Poetry::Figma::TokenPull.new(state(size("radius", 6.0, 10.0)), host_css: host).report("x.json")
      report.lines.grep(/\ACarried over/)
    end

    assert_equal ["Carried over from the host's design-overrides.css: 1 value.\n"],
                 carried.call(":root {\n  --accent: oklch(0.6 0.1 200);\n}\n")
    assert_equal ["Carried over from the host's design-overrides.css: 2 values.\n"],
                 carried.call(":root {\n  --accent: oklch(0.6 0.1 200);\n  --radius: 0.5rem;\n}\n")
  end

  def test_the_report_says_how_many_variables_have_no_base_in_words_that_agree_with_the_count
    legacy = lambda do |*names|
      variables = names.map { |name| color(name, light: ORANGE, base: nil, css: {}) }
      Poetry::Figma::TokenPull.new(state(*variables)).report("x.json").lines.grep(/no base/)
    end

    assert_equal ["1 variable has no base yet; apply the plan once to record it.\n"], legacy.call("chart-1")
    assert_equal ["2 variables have no base yet; apply the plan once to record them.\n"],
                 legacy.call("chart-1", "chart-2")
  end

  # --- the token file ------------------------------------------------------------------------

  def test_the_token_file_lists_each_modes_colors_by_name
    host = ":root {\n  --ring: oklch(0.6 0.1 200);\n}\n"
    tokens = Poetry::Figma::TokenPull.new(state(color("accent", light: ORANGE)), host_css: host).tokens

    assert_equal %w[accent ring], tokens.dig("color", "light").keys
    assert_equal ["color"], tokens.keys
  end

  def test_a_translucent_color_keeps_its_alpha_and_an_opaque_one_has_none
    tokens = Poetry::Figma::TokenPull.new(state(color("primary", light: ORANGE.merge("a" => 0.5)),
                                                color("accent", light: ORANGE))).tokens

    assert_in_delta 0.5, tokens.dig("color", "light", "primary", "$value", "alpha")
    assert_equal %w[colorSpace components], tokens.dig("color", "light", "accent", "$value").keys
  end

  def test_the_hosts_radius_is_carried_when_the_file_leaves_it
    host = ":root {\n  --radius: 0.5rem;\n}\n"
    tokens = Poetry::Figma::TokenPull.new(state(color("accent", light: ORANGE)), host_css: host).tokens

    assert_equal({ "radius" => { "$type" => "dimension", "$value" => "0.5rem" } }, tokens["dimension"])
  end

  # --- what counts as an edit ---------------------------------------------------------------------

  def test_a_size_within_a_hundredth_of_a_pixel_is_unchanged
    names = lambda do |now, was|
      Poetry::Figma::TokenPull.new(state(size("radius", now, was))).changes.map(&:name)
    end

    assert_empty names.call(10.0, 10.0)
    assert_empty names.call(0.01, 0.0)
    assert_equal %w[radius], names.call(10.02, 10.0)
  end

  def test_a_value_of_another_kind_than_its_base_is_an_edit
    kinds = [[6.0, ORANGE], [ORANGE, 6.0], ["6px", ORANGE], [ORANGE, "6px"]]
    kinds.each do |now, was|
      variable = size("radius", now, was)

      assert_equal([[was, now]], Poetry::Figma::TokenPull.new(state(variable)).changes.map { [it.from, it.to] })
    end
  end

  def test_each_change_is_classified_by_what_the_pull_can_do_with_it
    changes = Poetry::Figma::TokenPull.new(everything).changes.to_h { |change| [change.name, change] }

    assert_equal({ "primary" => :import, "muted" => :import, "secondary" => :import, "success-strong" => :derived,
                   "accent" => :unreadable, "card" => :mode, "chart-1" => :no_base, "radius" => :import,
                   "radius-md" => :derived, "brand-accent" => :new }, changes.transform_values(&:status))
    assert_equal [nil, ORANGE], changes["chart-1"].to_h.values_at(:from, :to)
    assert_equal "an alias to Other/blue", changes["accent"].note
  end

  def test_a_host_override_equal_to_the_base_is_no_conflict
    host = ":root {\n  --primary: oklch(0.205 0 0);\n}\n"
    primary = Poetry::Figma::TokenPull.new(edited, host_css: host).changes.find { |change| change.name == "primary" }

    assert_equal [:import, nil], [primary.status, primary.note]
  end
end
