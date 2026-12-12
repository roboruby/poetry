# frozen_string_literal: true

require "test_helper"

# A pull's override rules declared in config/poetry_components.yml (`bin/poetry figma pull --apply`, 2026-12-12):
# the list rewritten, an earlier pull's entries replaced, the app's own and the rest of the file kept.
class DeclarationsTest < Minitest::Test
  FILE = "app/assets/tailwind/figma-overrides.css"
  ENTRY = { "cn" => "cn-badge-variant-default", "files" => [FILE], "reason" => "From Figma: radius",
            "created" => "2026-12-12" }.freeze

  def write(text)
    Poetry::Figma::Declarations.write(text, [ENTRY], file: FILE)
  end

  def test_an_app_with_no_file_gets_the_list
    assert_equal [ENTRY], YAML.safe_load(write(""))["overrides"]
  end

  def test_the_list_goes_after_the_rest_of_the_file
    text = "---\ncomponents:\n  phone-mockup:\n    source: \"@poetry/phone-mockup\"\n"
    written = write(text)

    assert written.start_with?(text)
    assert_equal [ENTRY], YAML.safe_load(written)["overrides"]
    assert_equal({ "phone-mockup" => { "source" => "@poetry/phone-mockup" } }, YAML.safe_load(written)["components"])
  end

  def test_an_earlier_pulls_entries_give_way_and_the_apps_own_stay
    own = { "cn" => "cn-card", "files" => ["app/assets/tailwind/brand.css"], "reason" => "brand" }
    earlier = ENTRY.merge("cn" => "cn-badge-variant-outline")
    text = "overrides:\n#{YAML.dump([own, earlier]).delete_prefix("---\n")}components:\n  x:\n    source: y\n"
    written = YAML.safe_load(write(text))

    assert_equal [own, ENTRY], written["overrides"]
    assert_equal({ "x" => { "source" => "y" } }, written["components"])
  end

  def test_a_pulls_declarations_are_read_as_entries
    yaml = "- cn: \"cn-badge\"\n  files: [\"#{FILE}\"]\n  reason: \"From Figma\"\n  created: 2026-12-12\n"

    entry = { "cn" => "cn-badge", "files" => [FILE], "reason" => "From Figma", "created" => Date.new(2026, 12, 12) }

    assert_equal [entry], Poetry::Figma::Declarations.parse(yaml)
  end
end
