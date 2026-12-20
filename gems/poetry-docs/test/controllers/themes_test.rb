require "test_helper"

# The theme builder (/themes): the page renders the theme its address
# names, under its base theme's style, with the scoped preview CSS, the
# contrast report and the three outputs; /themes.md and /themes/DESIGN.md
# carry the same theme.
class ThemesTest < ActionDispatch::IntegrationTest
  Builder = Poetry::Docs::ThemeBuilder
  QUERY = { "base" => "vega", "neutral" => "zinc", "primary" => "blue", "radius" => "0.5rem" }.freeze

  test "the page renders the theme its address names" do
    get "/themes", params: QUERY
    builder = Builder.from_params(QUERY)

    assert_response :success
    assert_select "h1", "Theme Builder"
    assert_select "select[name=base] option[selected][value=vega]"
    assert_select "select[name=neutral] option[selected][value=zinc]"
    assert_select "[role=radiogroup] input[type=radio][name=primary][value=blue][checked]"
    assert_select "[role=radiogroup] input[type=radio][name=radius][value='0.5rem'][checked]"
    assert_equal builder.css, css_select("[data-slot=code-block][data-language=css] code").first&.text,
                 "the CSS the copy button copies"
    assert_select "[data-theme-preview]"
  end

  test "a submitted form lands on the theme's own address" do
    get "/themes", params: { "base" => "default", "neutral" => "neutral", "primary" => "rose", "color" => "",
                             "radius" => "1rem" }

    assert_redirected_to "/themes?primary=rose&radius=1rem"
    get "/themes", params: { "primary" => "rose", "radius" => "1rem" }

    assert_response :success
  end

  test "the page pins its base theme's style and sits out Turbo Drive" do
    get "/themes", params: { "base" => "lyra" }

    assert_select "html.style-lyra[data-style-pinned]"
    assert_select "body[data-turbo=false]"
    assert_select "meta[name=turbo-visit-control][content=reload]"
  end

  test "every other page keeps the stored style and Turbo" do
    get "/theming"

    assert_select "html.style-default"
    assert_select "html[data-style-pinned]", count: 0
    assert_select "body[data-turbo]", count: 0
  end

  test "the preview's CSS rides the head's nonce'd style, scoped to the preview" do
    get "/themes", params: { "primary" => "violet" }
    style = css_select("head style").find { |node| node.text.include?("[data-theme-preview]") }

    assert style, "no preview style in the head"
    assert_includes style.text, Builder.from_params("primary" => "violet").preview_css
    assert_includes style.text, "[data-swatch=violet] { background-color: "
    assert style["nonce"]
  end

  test "the DESIGN.md downloads under the name the import reads, and imports to the page's CSS" do
    get "/themes/DESIGN.md", params: QUERY

    assert_response :success
    assert_match %r{text/markdown}, response.content_type
    assert_match(/attachment; filename="theme.DESIGN.md"/, response.headers["Content-Disposition"])
    plan = Poetry::Core::DesignMd::Import.new.plan(Poetry::Core::DesignMd.parse(response.body))

    assert_equal Builder.from_params(QUERY).css, plan.css(source: Builder::SOURCE)
  end

  test "the prompt downloads this theme, switches a base theme, imports and checks" do
    get "/themes", params: QUERY
    prompt = Builder.from_params(QUERY).prompt(design_url: "http://www.example.com/themes/DESIGN.md?" \
                                                           "#{Builder.from_params(QUERY).query.to_query}")

    assert_includes prompt, %(curl -fsSL "http://www.example.com/themes/DESIGN.md?base=vega&neutral=zinc)
    assert_includes prompt, "bin/rails g poetry:install --theme vega"
    assert_includes prompt, %(bin/rails "poetry:design:import[theme.DESIGN.md]")
    assert prompt.end_with?("   bin/poetry check --design\n"), "the prompt ends on the check command"
    assert_includes response.body, ERB::Util.html_escape(prompt.lines.first.chomp)
    refute_includes Builder.from_params({}).prompt(design_url: "x"), "poetry:install"
  end

  test "kept colors under the floor are listed and the prompt forces the import" do
    get "/themes", params: { "neutral" => "zinc", "keep" => "1" }

    assert_select "[data-contrast=failing] li", 1
    assert_select "input[type=checkbox][name=keep][checked]"
    assert_includes response.body, "POETRY_DESIGN_FORCE=1 bin/rails"
  end

  test "moved colors are listed, and a theme that needs nothing says so" do
    get "/themes", params: { "neutral" => "zinc" }

    assert_select "[data-contrast=adjusted] li", 1
    get "/themes"

    assert_select "[data-contrast=pass]"
  end

  test "a choice it does not know is reported and its default stands" do
    get "/themes", params: { "primary" => "custom", "color" => "<b>nope</b>" }

    assert_response :success
    assert_select "[role=alert], [data-slot=alert]", /is not an opaque hex/
    assert_select "input[name=color][value='<b>nope</b>']"
    refute_includes response.body, "<b>nope</b>"
  end

  test "the markdown twin keeps the theme: the prompt, the contrast report and the CSS" do
    get "/themes", params: QUERY

    assert_select "link[rel=alternate][type='text/markdown'][href=?]", "/themes.md?#{Builder.from_params(QUERY).query.to_query}"
    get "/themes.md", params: QUERY

    assert_response :success
    body = response.body

    assert body.start_with?("# Theme Builder\n")
    assert_includes body, Builder.from_params(QUERY).css.chomp
    assert_includes body, "bin/rails g poetry:install --theme vega"
    assert_includes body, "- Adjusted to pass 4.5:1: [light] muted-foreground: "
  end
end
