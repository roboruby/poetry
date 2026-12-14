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

  def block(*entries) = "overrides:\n#{YAML.dump(entries).delete_prefix("---\n")}"

  def test_the_list_is_written_after_the_file_on_a_line_of_its_own
    assert_equal block(ENTRY), write("")
    assert_equal "a: 1\n#{block(ENTRY)}", write("a: 1")
    assert_equal "a: 1\n#{block(ENTRY)}", write("a: 1\n")
  end

  def test_the_list_is_rewritten_in_place_wherever_it_stands
    earlier = ENTRY.merge("cn" => "cn-badge-variant-outline")
    middle = "a: 1\n#{block(earlier)}components: {}\n"
    last = "a: 1\n#{block(earlier)}"

    assert_equal "a: 1\n#{block(ENTRY)}components: {}\n", write(middle)
    assert_equal "a: 1\n#{block(ENTRY)}", write(last)
  end

  # The rest of the file is left as it was: a comment at column 0 after the list's last entry heads what follows,
  # with any blank lines around it, wherever the list stands.
  def test_a_comment_after_the_list_stays_with_what_follows
    earlier = { "cn" => "cn-card", "files" => ["brand.css"] }
    comment = "# The components the app ships:\ncomponents: {}\n"

    assert_equal "#{block(earlier, ENTRY)}#{comment}", write("#{block(earlier)}#{comment}")
    assert_equal "#{block(earlier, ENTRY)}\n#{comment}", write("#{block(earlier)}\n#{comment}")
    assert_equal "#{block(earlier, ENTRY)}\n# Two lines\n\n#{comment}",
                 write("#{block(earlier)}\n# Two lines\n\n#{comment}")
    assert_equal "#{block(earlier, ENTRY)}# The last line\n", write("#{block(earlier)}# The last line\n")
    assert_equal "#{block(ENTRY)}#{comment}", write("overrides:\n#{comment}")
  end

  def test_an_empty_list_is_written_as_one
    text = "#{block(ENTRY)}components: {}\n"

    assert_equal "overrides: []\ncomponents: {}\n", Poetry::Figma::Declarations.write(text, [], file: FILE)
  end

  def test_an_entry_that_is_not_a_mapping_stays
    assert_equal block(7, ENTRY), write("overrides:\n- 7\n")
  end

  def test_a_file_that_is_not_a_mapping_has_no_list_to_keep
    assert_equal "- stray\n#{block(ENTRY)}", write("- stray\n")
  end
end
