# frozen_string_literal: true

require "test_helper"
require "rendering_helper"
require "json"
require "cgi"

# Renders through the dummy Rails host (poetry-ui's real components).
class RendererTest < Minitest::Test
  A2UI = Poetry::Agent::A2UI
  UPSTREAM = File.expand_path("../../../fixtures/a2ui/upstream", __dir__)
  FIXTURES = File.join(UPSTREAM, "catalogs/basic/v1/examples")
  # The basic catalogs' examples, v1.0 and v0.9.
  EXAMPLES = Dir[File.join(FIXTURES, "*.json")] +
             Dir[File.join(UPSTREAM, "catalogs/basic/v0_9/examples/*.json")]
  # The one example that shows a component outside the basic catalog.
  NOT_BASIC = { "native-grid.json" => ['unknown basic catalog component "CustomGrid"'] }.freeze

  def fixture(name)
    JSON.parse(File.read(File.join(FIXTURES, "#{name}.json")))["messages"]
  end

  def session_for(messages)
    A2UI::Session.new.tap { |session| session.apply_all(messages) }
  end

  def render(surface, **)
    renderer = A2UI::Renderer.new(surface, view: view_context, **)
    [renderer.call.to_s, renderer]
  end

  def basic_surface(components, data: {}, send_data_model: false)
    session = A2UI::Session.new
    session.apply({ "version" => "1.0", "createSurface" => { "surfaceId" => "s", "catalogId" => A2UI::Catalogs::Basic::ID,
                                                             "sendDataModel" => send_data_model, "dataModel" => data,
                                                             "components" => components } })

    assert_empty session.errors
    session.surface("s")
  end

  def test_every_official_example_renders_without_warnings
    assert_equal 87, EXAMPLES.size
    EXAMPLES.each do |path|
      session = session_for(JSON.parse(File.read(path))["messages"])

      assert_empty session.errors, path
      session.surfaces.each_value do |surface|
        html, renderer = render(surface, action_url: "/a2ui")

        assert_equal NOT_BASIC.fetch(File.basename(path), []), renderer.warnings, File.basename(path)
        assert_includes html, "id=\"a2ui-#{surface.id}\""
        assert_includes html, "data-version=\"#{surface.version}\""
      end
    end
  end

  def test_functions_format_the_product_card_and_the_track_list
    html, = render(session_for(fixture("product-card")).surface("gallery-product-card"))

    assert_includes html, "$199.99"
    assert_includes html, "(2,847 reviews)"

    html, = render(session_for(fixture("track-list")).surface("gallery-track-list"))

    assert_includes html, "<p>1</p>"
    assert_includes html, "<p>3</p>"
  end

  def test_renders_are_byte_identical_across_calls_and_carry_the_check_program
    surface = basic_surface(
      [{ "id" => "root", "component" => "Column", "children" => %w[email agree tabs modal go] },
       { "id" => "email", "component" => "TextField", "label" => "Email", "value" => { "@path" => "/email" },
         "@checks" => [{ "condition" => { "@call" => "email", "args" => { "value" => { "@path" => "/email" } } },
                         "message" => "Bad email" }] },
       { "id" => "agree", "component" => "CheckBox", "label" => "Agree", "value" => { "@path" => "/agree" } },
       { "id" => "tabs", "component" => "Tabs",
         "tabs" => [{ "title" => "One", "child" => "t1" }, { "title" => "Two", "child" => "t2" }] },
       { "id" => "t1", "component" => "Text", "text" => "first" },
       { "id" => "t2", "component" => "Text", "text" => "second" },
       { "id" => "modal", "component" => "Modal", "trigger" => "mt", "content" => "t2" },
       { "id" => "mt", "component" => "Button", "child" => "t1" },
       { "id" => "go", "component" => "Button", "child" => "t1", "action" => { "event" => { "name" => "go" } },
         "@checks" => [{ "condition" => { "@call" => "required", "args" => { "value" => { "@path" => "/email" } } },
                         "message" => "Email first" }] }],
      data: { "email" => "", "agree" => false }
    )
    first, renderer = render(surface, action_url: "/a2ui")
    second, = render(surface, action_url: "/a2ui")

    assert_empty renderer.warnings
    assert_equal first, second
    assert_match(/id="poetry-tabs-a2ui-s-tabs-trigger-tab-0"/, first)
    assert_match(/id="poetry-dialog-a2ui-s-modal-title"/, first)
    assert_includes first, 'data-controller="poetry--agent--a2ui-surface"'
    assert_includes first, "data-action=\"input-&gt;poetry--agent--a2ui-surface#touch " \
                           "change-&gt;poetry--agent--a2ui-surface#touch " \
                           "turbo:morph-element-&gt;poetry--agent--a2ui-surface#morphed\""
    program = JSON.parse(CGI.unescapeHTML(first[/data-poetry--agent--a2ui-surface-program-value="([^"]*)"/, 1]))

    assert_equal %w[email go], program["checks"].keys
    assert_equal "/email", program["checks"]["email"]["path"], "a checked input names the path it binds"
    refute program["checks"]["go"].key?("path"), "a button binds nothing"
    assert_equal({ "/email" => "string", "/agree" => "boolean" }, program["inputs"])
    assert_match(/<input id="a2ui-s-email"[^>]* data-a2ui-key="email"/, first)
    assert_match(/<input id="a2ui-s-email"[^>]* aria-describedby="a2ui-s-email-error"/, first)
    assert_match(Regexp.new('<p id="a2ui-s-email-error" class="text-sm text-destructive" role="alert" ' \
                            'hidden="hidden" data-a2ui-error-for="email"></p>'), first)
    assert_match(/<button[^>]* data-a2ui-key="go"/, first)
    assert_match(%r{<p id="a2ui-s-go-error"[^>]* hidden="hidden" data-a2ui-error-for="go"></p>}, first)
    refute_match(/data-a2ui-error-for="agree"/, first)
  end

  def test_two_surfaces_never_share_ids
    components = [{ "id" => "root", "component" => "Tabs", "tabs" => [{ "title" => "One", "child" => "t" }] },
                  { "id" => "t", "component" => "Text", "text" => "x" }]
    session = A2UI::Session.new
    session.apply({ "version" => "1.0", "createSurface" => { "surfaceId" => "a", "catalogId" => A2UI::Catalogs::Basic::ID,
                                                             "components" => components } })
    session.apply({ "version" => "1.0", "createSurface" => { "surfaceId" => "b", "catalogId" => A2UI::Catalogs::Basic::ID,
                                                             "components" => components } })
    ids_a = render(session.surface("a")).first.scan(/ id="([^"]+)"/).flatten
    ids_b = render(session.surface("b")).first.scan(/ id="([^"]+)"/).flatten

    assert_empty ids_a & ids_b
    assert_equal ids_a.length, ids_a.uniq.length
  end

  def test_choice_pickers_render_chips_and_filterable_comboboxes
    surface = basic_surface(
      [{ "id" => "root", "component" => "Column", "children" => %w[size toppings city tags] },
       { "id" => "size", "component" => "ChoicePicker", "label" => "Size", "displayStyle" => "chips",
         "options" => [{ "label" => "S", "value" => "s" }, { "label" => "M", "value" => "m" }],
         "value" => { "@path" => "/size" } },
       { "id" => "toppings", "component" => "ChoicePicker", "label" => "Toppings", "variant" => "multipleSelection",
         "displayStyle" => "chips",
         "options" => [{ "label" => "Nuts", "value" => "nuts" }, { "label" => "Cream", "value" => "cream" }],
         "value" => { "@path" => "/toppings" } },
       { "id" => "city", "component" => "ChoicePicker", "label" => "City", "filterable" => true,
         "options" => [{ "label" => "Lisbon", "value" => "lis" }, { "label" => "Porto", "value" => "opo" }],
         "value" => { "@path" => "/city" } },
       { "id" => "tags", "component" => "ChoicePicker", "label" => "Tags", "filterable" => true,
         "variant" => "multipleSelection",
         "options" => [{ "label" => "A", "value" => "a" }, { "label" => "B", "value" => "b" }],
         "value" => { "@path" => "/tags" } }],
      data: { "size" => ["m"], "toppings" => ["nuts"], "city" => ["opo"], "tags" => %w[a b] }
    )
    html, renderer = render(surface, action_url: "/a2ui")

    assert_empty renderer.warnings
    assert_match(/<div data-a2ui-key="size"[^>]* data-poetry--core--roving-focus-orientation-value="horizontal"/, html)
    assert_match(/<div data-a2ui-key="size"[^>]* class="cn-radio-group w-full a2ui-chips"/, html, "single-select chips")
    assert_match(/<fieldset class="a2ui-chips">/, html, "multi-select chips")
    chip = "a2ui-s-toppings-nuts-box"
    row = %r{<button id="#{chip}"[^>]* data-slot="checkbox".*?</button>.*?<label[^>]* for="#{chip}">Nuts</label>}m

    assert_match row, html, "each choice beside its visible label"
    refute_match(/aria-label="Nuts"/, html)
    assert_match(%r{<select[^>]* name="a2ui\[values\]\[/city\]"}, html)
    assert_match(%r{<select[^>]* name="a2ui\[values\]\[/tags\]\[\]"[^>]* multiple}, html)
    assert_match(/<option[^>]* value="opo"[^>]* selected/, html)
    assert_equal 2, html.scan(/<option[^>]* value="[ab]"[^>]* selected/).length
  end

  def test_check_failures_render_under_their_controls
    surface = basic_surface(
      [{ "id" => "root", "component" => "Column", "children" => %w[email agree go] },
       { "id" => "email", "component" => "TextField", "label" => "Email", "value" => { "@path" => "/email" } },
       { "id" => "agree", "component" => "CheckBox", "label" => "Agree", "value" => { "@path" => "/agree" } },
       { "id" => "go", "component" => "Button", "child" => "gl", "action" => { "event" => { "name" => "go" } } },
       { "id" => "gl", "component" => "Text", "text" => "Go" }],
      data: { "email" => "nope", "agree" => false }
    )
    errors = { "email" => [{ message: "Invalid email format" }], "agree" => [{ message: "Required" }],
               "go" => [{ message: "Fix the form first" }] }
    html, renderer = render(surface, action_url: "/a2ui", errors: errors)

    assert_empty renderer.warnings
    assert_match(%r{<input[^>]* name="a2ui\[values\]\[/email\]"[^>]* aria-invalid="true"}, html)
    assert_match(Regexp.new('<p id="a2ui-s-email-error" class="text-sm text-destructive" role="alert" ' \
                            'data-a2ui-error-for="email">Invalid email format</p>'), html)
    assert_match(Regexp.new('<p id="a2ui-s-agree-error" class="text-sm text-destructive" role="alert" ' \
                            'data-a2ui-error-for="agree">Required</p>'), html)
    assert_match(Regexp.new('<p id="a2ui-s-go-error" class="text-sm text-destructive" role="alert" ' \
                            'data-a2ui-error-for="go">Fix the form first</p>'), html)
    assert_equal "Fix the form first", renderer.error_for(surface.component("go"))
    assert_nil renderer.error_for(surface.component("gl"))
  end

  def test_the_login_form_is_a_form_of_named_inputs_and_a_submit_button
    surface = session_for(fixture("scaffold-simple-login-form")).surface("gallery-simple-login-form")
    html, renderer = render(surface, action_url: "/a2ui/action")

    assert_empty renderer.warnings
    assert_match(%r{<form[^>]* id="a2ui-gallery-simple-login-form"[^>]* action="/a2ui/action"[^>]* method="post"}, html)
    assert_includes html, 'name="a2ui[surface]" value="gallery-simple-login-form"'
    assert_includes html, "<h2>Login</h2>"
    assert_match(%r{<label[^>]* for="a2ui-gallery-simple-login-form-username_field">Username</label>}, html)
    assert_match(%r{<input[^>]* type="text"[^>]* name="a2ui\[values\]\[/username\]"}, html)
    assert_match(%r{<input[^>]* type="password"[^>]* name="a2ui\[values\]\[/password\]"}, html)
    assert_match(%r{<button[^>]* name="a2ui\[action\]"[^>]* value="submit_button"[^>]*>.*?Sign In.*?</button>}m, html)
    assert_match(/<button[^>]* type="submit"/, html)
  end

  def test_without_an_action_url_the_surface_is_a_container_and_buttons_are_inert
    surface = session_for(fixture("scaffold-simple-login-form")).surface("gallery-simple-login-form")
    html, = render(surface)

    assert_match(
      /\A<div id="a2ui-gallery-simple-login-form" data-a2ui-surface="gallery-simple-login-form" data-version="1">/, html
    )
    refute_includes html, "<form"
    assert_match(/<button[^>]* type="button"/, html)
    refute_includes html, "a2ui[action]"
  end

  def test_input_components_bind_by_pointer_and_carry_their_checks
    surface = basic_surface(
      [{ "id" => "root", "component" => "Column", "children" => %w[name email bio news size toppings volume when] },
       { "id" => "name", "component" => "TextField", "label" => "Name", "value" => { "@path" => "/name" },
         "@checks" => [{ "condition" => { "@call" => "required", "args" => { "value" => { "@path" => "/name" } } } },
                       { "condition" => { "@call" => "length",
                                          "args" => { "value" => { "@path" => "/name" }, "min" => 2,
                                                      "max" => 40 } } }] },
       { "id" => "email", "component" => "TextField", "label" => "Email", "value" => { "@path" => "/email" },
         "placeholder" => "you@example.com",
         "@checks" => [{ "condition" => { "@call" => "email", "args" => { "value" => { "@path" => "/email" } } } },
                       { "condition" => { "@call" => "regex",
                                          "args" => { "value" => { "@path" => "/email" }, "pattern" => ".+@.+" } } }] },
       { "id" => "bio", "component" => "TextField", "label" => "Bio", "variant" => "longText",
         "value" => { "@path" => "/bio" } },
       { "id" => "news", "component" => "CheckBox", "label" => "Newsletter", "value" => { "@path" => "/news" } },
       { "id" => "size", "component" => "ChoicePicker", "label" => "Size", "value" => { "@path" => "/size" },
         "options" => [{ "label" => "Small", "value" => "s" }, { "label" => "Medium", "value" => "m" }] },
       { "id" => "toppings", "component" => "ChoicePicker", "label" => "Toppings", "variant" => "multipleSelection",
         "value" => { "@path" => "/toppings" },
         "options" => [{ "label" => "Nuts", "value" => "nuts" }, { "label" => "Cream", "value" => "cream" }] },
       { "id" => "volume", "component" => "Slider", "label" => "Volume", "min" => 0, "max" => 100, "steps" => 10,
         "value" => { "@path" => "/volume" } },
       { "id" => "when", "component" => "DateTimeInput", "enableDate" => true, "value" => { "@path" => "/when" },
         "min" => "2026-01-01" }],
      data: { "name" => "Ada", "email" => "", "bio" => "hi", "news" => true, "size" => ["m"], "toppings" => ["nuts"],
              "volume" => 40, "when" => "2026-09-02" }
    )
    html, renderer = render(surface, action_url: "/a2ui")

    assert_empty renderer.warnings
    assert_match(Regexp.new('<input id="a2ui-s-name" required="required" minlength="2" maxlength="40"[^>]* ' \
                            'type="text"[^>]* name="a2ui\\[values\\]\\[/name\\]" value="Ada"'), html)
    searched = Regexp.escape('pattern="[\s\S]*(?:.+@.+)[\s\S]*"')

    assert_match(Regexp.new("<input[^>]* #{searched}[^>]* type=\"email\"[^>]* " \
                            'name="a2ui\\[values\\]\\[/email\\]"[^>]* placeholder="you@example.com"'), html,
                 "a regex check searches, so the native pattern lets anything stand around it")
    assert_match(%r{<textarea[^>]* name="a2ui\[values\]\[/bio\]"[^>]*>\s*hi</textarea>}, html)
    assert_match(%r{<input type="hidden" name="a2ui\[values\]\[/news\]" value="false"}, html)
    assert_match(%r{<input type="checkbox"[^>]* name="a2ui\[values\]\[/news\]" value="true" checked}, html)
    assert_includes html, 'role="radiogroup"'
    assert_match(%r{type="radio"[^>]* name="a2ui\[values\]\[/size\]"[^>]* value="m"[^>]* checked}, html)
    assert_match(%r{<input type="hidden" name="a2ui\[values\]\[/toppings\]\[\]" value=""}, html)
    assert_match(%r{type="checkbox"[^>]* name="a2ui\[values\]\[/toppings\]\[\]" value="nuts" checked}, html)
    assert_match(%r{type="checkbox"[^>]* name="a2ui\[values\]\[/toppings\]\[\]" value="cream"(?! checked)}, html)
    assert_match(/data-poetry--core--slider-step-value="10"/, html)
    assert_match(%r{name="a2ui\[values\]\[/volume\]"[^>]* value="40"}, html)
    assert_match(
      %r{<input[^>]* min="2026-01-01"[^>]* type="date"[^>]* name="a2ui\[values\]\[/when\]" value="2026-09-02"}, html
    )
  end

  def test_a_text_bound_to_the_agent_s_function_renders_empty_then_its_answer_in_a_newer_version
    session = A2UI::Session.new(agent_functions: true)
    session.apply({ "version" => "1.0",
                    "createSurface" => { "surfaceId" => "s", "catalogId" => A2UI::Catalogs::Basic::ID,
                                         "components" => [{ "id" => "root", "component" => "Text",
                                                            "text" => { "@call" => "fetchGreeting",
                                                                        "args" => { "user" => "Ada" } } }] } })
    waiting, renderer = render(session.surface("s"))

    assert_empty renderer.warnings, "a binding that waits is not a problem"
    refute_includes waiting, "Hello"
    message = session.agent_calls.shift
    body = { "functionCallId" => message.dig("callAgentFunction", "functionCallId"), "value" => "Hello, Ada" }

    assert_equal ["s"], session.apply({ "version" => "1.0", "agentFunctionResponse" => body })
    answered, = render(session.surface("s"))

    assert_includes answered, "Hello, Ada"
    assert_operator answered[/data-version="(\d+)"/, 1].to_i, :>, waiting[/data-version="(\d+)"/, 1].to_i
    assert_empty session.agent_calls
  end

  def test_a_text_bound_to_a_function_the_app_answers_itself_renders_its_answer_at_once
    session = A2UI::Session.new(agent_functions: { "fetchGreeting" => ->(args) { "Hello, #{args["user"]}" } })
    session.apply({ "version" => "1.0",
                    "createSurface" => { "surfaceId" => "s", "catalogId" => A2UI::Catalogs::Basic::ID,
                                         "components" => [{ "id" => "root", "component" => "Text",
                                                            "text" => { "@call" => "fetchGreeting",
                                                                        "args" => { "user" => "Ada" } } }] } })
    html, renderer = render(session.surface("s"))

    assert_includes html, "Hello, Ada"
    assert_empty renderer.warnings
    assert_empty session.agent_calls
    assert_empty session.errors
  end

  def test_a_boolean_property_reads_by_the_protocol_s_coercion
    box = lambda do |value|
      html, = render(basic_surface([{ "id" => "root", "component" => "Row", "children" => ["box"],
                                      "@accessibility" => { "hidden" => { "@path" => "/agree" } } },
                                    { "id" => "box", "component" => "CheckBox", "label" => "Agree",
                                      "value" => { "@path" => "/agree" } }],
                                   data: { "agree" => value }))
      [html.match?(/<input[^>]*type="checkbox"[^>]*checked="checked"/),
       html.match?(/<div class="flex flex-row[^"]*" aria-hidden="true">/)]
    end

    assert_equal [true, true], box.call(true)
    assert_equal [true, true], box.call("TRUE"), "the string true in any letter case"
    assert_equal [true, true], box.call(1)
    assert_equal [false, false], box.call("yes"), "any other string is false"
    assert_equal [false, false], box.call(0)
    assert_equal [false, false], box.call(nil)
  end

  def test_a_list_style_makes_a_numbered_or_a_bulleted_list
    list = lambda do |style|
      html, = render(basic_surface([{ "id" => "root", "component" => "List", "children" => %w[a b],
                                      "listStyle" => style },
                                    { "id" => "a", "component" => "Text", "text" => "one" },
                                    { "id" => "b", "component" => "Text", "text" => "two" }]))
      html
    end

    ordered = '<ol class="flex gap-2 flex-col overflow-y-auto items-stretch list-decimal ps-6">'

    assert_match(%r{#{Regexp.escape(ordered)}<li>.*one.*</li><li>.*two.*</li></ol>}m, list.call("ordered"))
    assert_match(/<ul class="[^"]* list-disc ps-6"><li>/, list.call("unordered"))
    refute_match(/<li>/, list.call("none"), "none stays a plain container")
  end

  def test_tabs_modal_divider_list_media_and_weights
    surface = basic_surface(
      [{ "id" => "root", "component" => "Column", "children" => %w[tabs modal div list img video audio icon row] },
       { "id" => "tabs", "component" => "Tabs",
         "tabs" => [{ "title" => "One", "child" => "t1" }, { "title" => "Two", "child" => "t2" }] },
       { "id" => "t1", "component" => "Text", "text" => "first", "variant" => "caption" },
       { "id" => "t2", "component" => "Text", "text" => "second" },
       { "id" => "modal", "component" => "Modal", "trigger" => "mt", "content" => "mc" },
       { "id" => "mt", "component" => "Button", "child" => "mtl", "variant" => "borderless" },
       { "id" => "mtl", "component" => "Text", "text" => "Open **details**" },
       { "id" => "mc", "component" => "Text", "text" => "Inside" },
       { "id" => "div", "component" => "Divider", "axis" => "vertical" },
       { "id" => "list", "component" => "List", "direction" => "horizontal", "children" => ["t2"] },
       { "id" => "img", "component" => "Image", "url" => "https://example.com/a.png", "fit" => "cover",
         "variant" => "avatar",
         "description" => "Ada" },
       { "id" => "video", "component" => "Video", "url" => "https://example.com/a.mp4",
         "posterUrl" => "https://example.com/p.png" },
       { "id" => "audio", "component" => "AudioPlayer", "url" => "https://example.com/a.mp3",
         "description" => "Track" },
       { "id" => "icon", "component" => "Icon", "name" => "play" },
       { "id" => "row", "component" => "Row", "justify" => "spaceBetween", "align" => "center", "children" => %w[w1 w2],
         "@accessibility" => { "label" => "Totals" } },
       { "id" => "w1", "component" => "Text", "text" => "left", "weight" => 2 },
       { "id" => "w2", "component" => "Text", "text" => "right" }]
    )
    html, renderer = render(surface)

    assert_empty renderer.warnings
    assert_includes html, 'role="tablist"'
    assert_match(%r{<button[^>]* role="tab"[^>]*>One</button>}, html)
    assert_includes html, 'data-controller="poetry--core--dialog"'
    assert_match(%r{<button[^>]* data-action="poetry--core--dialog#open"[^>]*>.*?Open details.*?</button>}m, html)
    assert_includes html, "Inside"
    assert_match(/data-slot="separator" data-orientation="vertical"/, html)
    assert_includes html, "flex-row overflow-x-auto"
    assert_match(
      %r{<img src="https://example.com/a.png" alt="Ada" class="rounded-md object-cover size-10 rounded-full"}, html
    )
    assert_match(%r{<video controls="controls" src="https://example.com/a.mp4" poster="https://example.com/p.png"},
                 html)
    assert_match(%r{<audio controls="controls" src="https://example.com/a.mp3" aria-label="Track"}, html)
    assert_includes html, 'data-slot="icon"'
    assert_match(Regexp.new('<div class="flex flex-row gap-4 justify-between items-center" aria-label="Totals">' \
                            '<div style="flex: 2 1 0%">'), html)
    assert_includes html, 'class="text-sm text-muted-foreground"><p>first</p></div>'
  end

  def test_buttons_link_for_open_url_and_warn_for_other_local_actions
    surface = basic_surface(
      [{ "id" => "root", "component" => "Column", "children" => %w[link other] },
       { "id" => "link", "component" => "Button", "child" => "l1", "variant" => "primary",
         "action" => { "functionCall" => { "@call" => "openUrl",
                                           "args" => { "url" => "https://example.com/docs" } } } },
       { "id" => "l1", "component" => "Text", "text" => "Docs" },
       { "id" => "other", "component" => "Button", "child" => "l2",
         "action" => { "functionCall" => { "@call" => "openUrl", "args" => { "url" => "javascript:alert(1)" } } } },
       { "id" => "l2", "component" => "Text", "text" => "Nope" }]
    )
    html, renderer = render(surface, action_url: "/a2ui")

    assert_match(%r{<a[^>]* href="https://example.com/docs"[^>]*>.*?Docs.*?</a>}m, html)
    assert_match(%r{<button[^>]* disabled[^>]*>.*?Nope.*?</button>}m, html)
    assert_equal ['function "openUrl": openUrl: only http, https, mailto and tel URLs open'], renderer.warnings
  end

  def test_v0_9_leniencies_render_with_a_warning
    session = A2UI::Session.new
    flat = { "call" => "required", "args" => { "value" => { "path" => "/name" } }, "message" => "Name?" }
    create = { "surfaceId" => "old", "catalogId" => A2UI::Catalogs::Basic::V0_9_IDS.first }
    session.apply_all([{ "version" => "v0.9", "createSurface" => create },
                       { "version" => "v0.9", "updateComponents" => { "surfaceId" => "old", "components" => [
                         { "id" => "root", "component" => "Column", "children" => %w[name go] },
                         { "id" => "name", "component" => "TextField", "label" => "Name",
                           "value" => { "path" => "/name" }, "checks" => [flat] },
                         { "id" => "go", "component" => "Button", "child" => "go_label",
                           "action" => { "name" => "go", "context" => {} } },
                         { "id" => "go_label", "component" => "Text", "text" => "Go" }
                       ] } }])
    html, renderer = render(session.surface("old"), action_url: "/a2ui")

    assert_includes html, 'required="required"'
    assert_match(/name="a2ui\[action\]"/, html)
    assert_includes html, 'type="submit"'
    assert_equal ["TextField \"name\": a check rule without `condition` (the v0.9 docs' flat form) is read as one",
                  "Button \"go\": an action without `event` (the v0.9 docs' shorthand) is read as one"],
                 renderer.warnings
  end

  # A v0.9 TextField's validationRegexp goes through the dialect, as a
  # regex check's pattern does: the browser searches as the check does,
  # and never meets a pattern the dialect or its safety check refuses.
  def test_a_v0_9_validation_regexp_becomes_the_dialects_native_pattern
    session = A2UI::Session.new
    create = { "surfaceId" => "zip", "catalogId" => A2UI::Catalogs::Basic::V0_9_IDS.first }
    field = ->(id, regexp) { { "id" => id, "component" => "TextField", "label" => id, "validationRegexp" => regexp } }
    session.apply_all([{ "version" => "v0.9", "createSurface" => create },
                       { "version" => "v0.9", "updateComponents" => { "surfaceId" => "zip", "components" => [
                         { "id" => "root", "component" => "Column", "children" => %w[code risky] },
                         field.call("code", "[0-9]{5}"), field.call("risky", "(a+)+$")
                       ] } }])
    html, = render(session.surface("zip"))
    searched = Regexp.escape('pattern="[\s\S]*(?:\d{5})[\s\S]*"')

    assert_match(Regexp.new("<input id=\"a2ui-zip-code\" #{searched}"), html,
                 "the dialect's native form, and text may stand on either side of a match, as the check searches")
    assert_match(/<input id="a2ui-zip-risky"(?![^>]*pattern=)[^>]*>/, html, "a refused pattern is not handed on")
    assert_equal 1, html.scan("pattern=").size
  end

  def test_accessibility_attributes_reach_the_element
    surface = basic_surface([{ "id" => "root", "component" => "Row", "children" => [],
                               "@accessibility" => { "label" => "Totals", "description" => "Updated live",
                                                     "live" => "polite", "hidden" => false } }])
    html, = render(surface)

    assert_includes html, 'aria-label="Totals"'
    assert_includes html, 'aria-description="Updated live"'
    assert_includes html, 'aria-live="polite"'
    refute_includes html, "aria-hidden"
  end

  def test_a_bare_accessibility_key_reads_as_its_version_writes_it
    earlier = basic_surface([{ "id" => "root", "component" => "Row", "children" => [],
                               "accessibility" => { "label" => "Totals" } }])

    assert_includes render(earlier).first, 'aria-label="Totals"', "v1.0's earlier drafts wrote the key bare"
    session = A2UI::Session.new
    create = { "surfaceId" => "old", "catalogId" => A2UI::Catalogs::Basic::V0_9_IDS.first }
    row = { "id" => "root", "component" => "Row", "children" => [], "accessibility" => { "label" => "Totals" } }
    session.apply_all([{ "version" => "v0.9", "createSurface" => create },
                       { "version" => "v0.9", "updateComponents" => { "surfaceId" => "old", "components" => [row] } }])

    assert_includes render(session.surface("old")).first, 'aria-label="Totals"', "and v0.9 still does"
  end

  def test_unknown_components_and_dangling_references_warn_and_render_nothing
    surface = basic_surface([{ "id" => "root", "component" => "Column", "children" => %w[ghost mystery text] },
                             { "id" => "mystery", "component" => "Hologram" },
                             { "id" => "text", "component" => "Text", "text" => "still here" }])
    html, renderer = render(surface)

    assert_includes html, "still here"
    assert_equal ['unknown component id "ghost"', 'unknown basic catalog component "Hologram"'], renderer.warnings
  end

  def test_library_refusals_become_warnings
    surface = basic_surface([{ "id" => "root", "component" => "Column", "children" => %w[icon text] },
                             { "id" => "icon", "component" => "Icon", "name" => "no-such-icon" },
                             { "id" => "text", "component" => "Text", "text" => "ok" }])
    html, renderer = render(surface)

    assert_includes html, "ok"
    assert_equal 1, renderer.warnings.length
    assert_match(/\AIcon "icon": /, renderer.warnings.first)
  end

  def test_templates_render_once_per_item_with_relative_bindings
    surface = session_for(fixture("track-list")).surface("gallery-track-list")
    html, = render(surface)

    assert_includes html, "Weightless"
    assert_equal surface.data["tracks"].length, html.scan('alt=""').length
  end

  def test_the_native_catalog_renders_registry_components_slots_and_bound_inputs
    session = A2UI::Session.new
    session.apply({ "version" => "1.0", "createSurface" => {
                    "surfaceId" => "plan", "catalogId" => A2UI::Catalog::DEFAULT_ID,
                    "dataModel" => { "plan" => "Team", "seats" => 5 },
                    "components" => [
                      { "id" => "root", "component" => "Card", "title" => "ttl", "description" => "dsc",
                        "children" => %w[badge seats tabs cta] },
                      { "id" => "ttl", "component" => "Typeset", "text" => { "@path" => "/plan" } },
                      { "id" => "dsc", "component" => "Typeset", "text" => "Billed <monthly>" },
                      { "id" => "badge", "component" => "Badge", "variant" => "secondary", "text" => "popular" },
                      { "id" => "seats", "component" => "Input", "type" => "number",
                        "value" => { "@path" => "/seats" } },
                      { "id" => "tabs", "component" => "Tabs", "label" => "Details", "tabs" => %w[tab1 tab2] },
                      { "id" => "tab1", "component" => "Typeset", "text" => "Overview", "children" => ["o"] },
                      { "id" => "o", "component" => "Typeset", "text" => "Everything included." },
                      { "id" => "tab2", "component" => "Typeset", "text" => "Limits" },
                      { "id" => "cta", "component" => "Button", "variant" => "default", "text" => "Choose plan",
                        "@accessibility" => { "label" => "Choose the Team plan" },
                        "action" => { "event" => { "name" => "choose",
                                                   "context" => { "seats" => { "@path" => "/seats" } } } } }
                    ]
                  } })

    assert_empty session.errors

    surface = session.surface("plan")
    html, renderer = render(surface, action_url: "/a2ui")

    assert_empty renderer.warnings
    assert_match(%r{<h3 data-slot="card-title"[^>]*><div class="typeset"[^>]*>Team</div></h3>}, html)
    assert_includes html, "Billed &lt;monthly&gt;"
    assert_match(/data-slot="badge" data-variant="secondary"[^>]*>popular</, html)
    assert_match(%r{<input[^>]* type="number"[^>]* name="a2ui\[values\]\[/seats\]" value="5"}, html)
    assert_match(%r{<button[^>]* role="tab"[^>]*>Overview</button>}, html)
    assert_includes html, "Everything included."
    assert_match(%r{<button[^>]* aria-label="Choose the Team plan"[^>]*>.*?Choose plan.*?</button>}m, html)
    assert_match(/name="a2ui\[action\]" value="cta"/, html)
    assert_equal [{ path: "/seats", kind: :string }], surface.inputs

    action = session.action(surface_id: "plan", source: "cta", values: { "/seats" => "12" })

    assert_equal({ "seats" => "12" }, action.to_h.dig("action", "context"))
  end

  # A required option an agent never sets (Field's id, the control its
  # label names) builds on the render-stable key instead of vanishing
  # into a warning - the values tier refuses a Field without one.
  def test_the_native_catalog_supplies_a_required_id_the_agent_never_sets
    session = A2UI::Session.new
    session.apply({ "version" => "1.0", "createSurface" => {
                    "surfaceId" => "plan", "catalogId" => A2UI::Catalog::DEFAULT_ID,
                    "dataModel" => { "seats" => 5 },
                    "components" => [
                      { "id" => "root", "component" => "Field", "label_text" => "Seats", "children" => ["seats"] },
                      { "id" => "seats", "component" => "Input", "type" => "number",
                        "value" => { "@path" => "/seats" } }
                    ]
                  } })

    assert_empty session.errors
    html, renderer = render(session.surface("plan"), action_url: "/a2ui")

    assert_empty renderer.warnings
    assert_match(%r{<label[^>]* for="a2ui-plan-root"[^>]*>.*?Seats.*?</label>}m, html)
    assert_match(%r{<input[^>]* type="number"[^>]* name="a2ui\[values\]\[/seats\]" value="5"}, html)
  end

  def test_the_native_catalog_warns_on_unknown_components
    session = A2UI::Session.new
    session.apply({ "version" => "1.0",
                    "createSurface" => { "surfaceId" => "n", "catalogId" => A2UI::Catalog::DEFAULT_ID,
                                         "components" => [{ "id" => "root", "component" => "Bogus" }] } })
    _html, renderer = render(session.surface("n"))

    assert_equal ['unknown component "Bogus"'], renderer.warnings
  end

  def test_an_empty_surface_renders_its_wrapper
    session = A2UI::Session.new
    session.apply({ "version" => "1.0", "createSurface" => { "surfaceId" => "e" } })
    html, renderer = render(session.surface("e"), html: { class: "mt-4" })

    assert_equal '<div id="a2ui-e" data-a2ui-surface="e" data-version="0" class="mt-4"></div>', html
    assert_empty renderer.warnings
  end
end
