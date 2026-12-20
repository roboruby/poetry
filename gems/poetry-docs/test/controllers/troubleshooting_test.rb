require "test_helper"

# Troubleshooting: the registries' troubleshooting facts on each component's
# page and its markdown twin, and the guide (/troubleshooting) that gathers
# them under the install's own problems.
class TroubleshootingTest < ActionDispatch::IntegrationTest
  TEXTAREA_SYMPTOM = "`rows: 4` still renders a one-line field."

  test "a component page lists its problems after the styling section" do
    get "/components/textarea"

    assert_response :success
    assert_select "section[data-troubleshooting]" do
      assert_select "h2#troubleshooting", "Troubleshooting"
      assert_select "dt", "rows: 4 still renders a one-line field."
      assert_select "dt code", "rows: 4"
      assert_select "dd code", "class: \"min-h-24\""
    end
    assert_operator response.body.index('id="troubleshooting"'), :>, response.body.index('id="styling"')
  end

  test "a component with no known problems has no section" do
    get "/components/button"

    assert_response :success
    assert_select "section[data-troubleshooting]", count: 0
  end

  test "a component's markdown twin carries the problems as TROUBLE lines" do
    get "/components/textarea.md"

    assert_response :success
    assert_includes response.body, "- TROUBLE: #{TEXTAREA_SYMPTOM} FIX: The field grows with its text"
  end

  test "the guide gives each install problem as you see it, with its fix and its check" do
    get "/troubleshooting"

    assert_response :success
    assert_select "h1", "Troubleshooting"
    Poetry::Docs::TroubleshootingGuide::INSTALL.each do |problem|
      assert_select "[data-problem=?] h3##{problem.id}", problem.id, text: problem.symptom
    end
    assert_select "[data-problem=csp-styles]", text: /Caught by bin\/poetry doctor/
    assert_select "[data-problem=controllers-dead]", text: /Caught by/, count: 0
  end

  test "the guide gathers every component's problems, each linked to its page" do
    get "/troubleshooting"

    components = Poetry::Docs::TroubleshootingGuide.components.map { |entry, _| entry.slug }

    assert_includes components, "textarea"
    assert_includes components, "toast"
    assert_select "[data-problem-component]", count: components.size
    assert_select "[data-problem-component=textarea]" do
      assert_select "h3 a[href=?]", "/components/textarea", "Textarea"
      assert_select "dt", "rows: 4 still renders a one-line field."
      assert_select "dt code", "rows: 4"
    end
  end

  test "the guide's markdown twin has both halves and links each component's twin" do
    get "/troubleshooting.md"

    assert_response :success
    assert_includes response.body, "# Troubleshooting"
    assert_includes response.body, "## Your install"
    assert_includes response.body, "Caught by `bin/poetry doctor` (its csp line)."
    assert_includes response.body, "### [Textarea](/components/textarea.md)"
    assert_includes response.body, "- **#{TEXTAREA_SYMPTOM}** The field grows with its text"
  end

  test "the guide is in the sidebar's Get Started section" do
    assert_includes Poetry::Docs::DocsCatalog.doc_sections.fetch("Get Started").map(&:slug), "troubleshooting"
  end
end
