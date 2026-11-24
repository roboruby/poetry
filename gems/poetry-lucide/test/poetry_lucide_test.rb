# frozen_string_literal: true

require_relative "test_helper"

class PoetryLucideTest < Minitest::Test
  def test_registers_the_lucide_set
    set = Poetry::Core::Icons.set(:lucide)

    assert_same Poetry::Lucide.set, set
  end

  # Render an icon offline - vendored files, no network.
  def test_fetches_vendored_inner_markup_offline
    markup = Poetry::Lucide.set.fetch(:trash)

    assert_includes markup, "<path"
    refute_includes markup, "<svg", "sets store INNER markup; the component owns the wrapper"
  end

  def test_the_full_set_is_vendored_at_the_pinned_commit
    assert_operator Poetry::Lucide.set.names.size, :>, 1500
    assert_match(/\A[0-9a-f]{40}\z/, Poetry::Lucide.vendored_commit)
  end

  def test_the_readme_count_and_the_pin_match_the_vendored_tree
    readme = File.read(File.expand_path("../README.md", __dir__))
    count = Poetry::Lucide.set.names.size.to_s.reverse.scan(/\d{1,3}/).join(",").reverse

    assert_includes readme, "#{count} icons"
    assert_equal PoetryLucide::Fetcher::PINNED_COMMIT, Poetry::Lucide.vendored_commit
  end

  # Lucide files every icon under words for what it is used for; a search
  # by meaning reads them.
  def test_icons_are_found_by_meaning_through_lucides_tags
    tags = Poetry::Lucide.tags
    names = Poetry::Lucide.set.names.map(&:to_s)

    assert_includes tags.fetch("trash"), "delete"
    assert_empty tags.keys - names, "a tagged name that is not a vendored icon"
    assert_operator tags.size, :>, names.size * 0.95, "nearly every icon carries tags"
    assert(tags.values.flatten.all? { |tag| tag.match?(/\A[a-z0-9][a-z0-9 .+&'-]*\z/) }, "tags are plain words")

    found = Poetry::Core::Icons.find("delete", :lucide).map { |match| match[:name] }

    assert_equal "delete", found.first
    assert_includes found, "trash"
    assert_equal "triangle-alert", Poetry::Core::Icons.find("warning triangle", :lucide).first[:name]
    assert_equal "search", Poetry::Core::Icons.find("search", :lucide).first[:name]
  end

  # The design tier's rule for a symbol standing in for an icon tells the
  # reader what to look the icon up by. Every one of its words finds an
  # icon here, and the common ones find the icon meant first.
  def test_every_word_the_glyph_rule_looks_an_icon_up_by_finds_one
    words = Poetry::Core::DesignLint::GLYPH_MEANINGS.values.uniq
    first = words.to_h { |word| [word, Poetry::Core::Icons.find(word, :lucide).first&.fetch(:name)] }

    assert_empty first.select { |_word, name| name.nil? }.keys
    { "menu" => "menu", "check" => "check", "x" => "x", "chevron down" => "chevron-down",
      "arrow right" => "arrow-right", "external link" => "external-link", "star" => "star",
      "sparkles" => "sparkles", "warning triangle" => "triangle-alert", "reload" => "refresh-cw",
      "alarm clock" => "alarm-clock", "settings" => "settings" }.each do |word, name|
      assert_equal name, first.fetch(word), word
    end
    assert_includes %w[arrow-down-up arrow-up-down], first.fetch("sorting")
  end

  # Lucide stopped drawing brands, and a brand is what an integrations
  # page asks for: the error says where brand marks are.
  def test_a_brand_asked_of_lucide_is_pointed_at_the_brand_set
    error = assert_raises(Poetry::Core::IconNotFound) { Poetry::Lucide.set.fetch(:github) }

    assert_includes error.message, "unknown icon :github (not in this set) - Lucide draws no brand marks"
    assert_includes error.message, "poetry_icon(name: :github, library: :simple_icons)"
    assert_includes assert_raises(Poetry::Core::IconNotFound) { Poetry::Lucide.set.fetch(:dashboard) }.message,
                    "try :\"layout-dashboard\""
    assert_equal "unknown icon :trsh (not in this set) - did you mean :trash?",
                 assert_raises(Poetry::Core::IconNotFound) { Poetry::Lucide.set.fetch(:trsh) }.message
  end

  # Lucide renamed icons upstream; the old names render through aliases.
  def test_renamed_icons_render_through_their_aliases
    aliases = Poetry::Lucide.aliases

    assert_equal "trash", aliases["trash-2"]
    assert_equal "face-slightly-smiling", aliases["smile"]
    assert_equal Poetry::Lucide.set.fetch(:trash), Poetry::Lucide.set.fetch(:"trash-2")
    assert_empty aliases.values.reject { |current| Poetry::Lucide.set.names.include?(current.to_sym) },
                 "every alias names a vendored icon"
    assert_empty aliases.keys.select { |old| Poetry::Lucide.set.names.include?(old.to_sym) },
                 "no alias shadows a current name"
  end

  def test_icon_names_are_traversal_safe
    assert_raises(Poetry::Core::IconNotFound) { Poetry::Lucide.set.fetch("../secrets") }
    refute_includes Poetry::Lucide.set, "../secrets"
  end

  # The fetch pipeline sanitizes a seeded malicious SVG.
  def test_sanitizer_strips_the_seeded_malicious_svg
    malicious = <<~SVG
      <svg xmlns="http://www.w3.org/2000/svg" onload="alert(1)">
        <script>alert("owned")</script>
        <foreignObject><body xmlns="http://www.w3.org/1999/xhtml">html</body></foreignObject>
        <use href="https://evil.example/sprite.svg#x"/>
        <use href="#local-ok"/>
        <image xlink:href="https://evil.example/x.png" xmlns:xlink="http://www.w3.org/1999/xlink"/>
        <path d="M0 0h24v24" onclick="alert(2)"/>
      </svg>
    SVG

    clean = PoetryLucide::Fetcher.new.sanitize(malicious)

    refute_includes clean, "<script"
    refute_includes clean, "foreignObject"
    refute_includes clean, "evil.example"
    refute_includes clean, "onclick"
    refute_includes clean, "onload"
    assert_includes clean, '<use href="#local-ok"/>', "same-document references survive"
    assert_includes clean, 'd="M0 0h24v24"', "the legitimate path survives"
  end

  def test_every_vendored_icon_is_clean
    # The pipeline's output is trusted at render time - verify the whole
    # vendored tree honors that trust.
    offenders = Poetry::Lucide.set.names.select do |name|
      markup = Poetry::Lucide.set.fetch(name)
      markup.match?(/<script|foreignObject|\son[a-z]+=|href="(?!#)[a-z]+:/i)
    end

    assert_empty offenders
  end
end
