# frozen_string_literal: true

require "test_helper"
require "json"

class SessionTest < Minitest::Test
  A2UI = Poetry::Agent::A2UI
  FIXTURES = File.expand_path("../../../fixtures/a2ui/upstream/catalogs/basic/v1/examples", __dir__)

  def rpc(id, call)
    { "version" => "1.0", "callRendererFunction" => { "functionCallId" => id, "callFunction" => call } }
  end

  def fixture(name)
    JSON.parse(File.read(File.join(FIXTURES, "#{name}.json")))["messages"]
  end

  def test_folds_the_login_form_example
    session = A2UI::Session.new

    assert_equal ["gallery-simple-login-form"], session.apply_all(fixture("scaffold-simple-login-form"))
    assert_empty session.errors

    surface = session.surface("gallery-simple-login-form")

    assert_instance_of A2UI::Catalogs::Basic, surface.catalog
    assert_equal %w[root form_title username_field password_field submit_button submit_label], surface.components.keys
    assert_equal [{ path: "/username", kind: :string }, { path: "/password", kind: :string }], surface.inputs
  end

  def test_create_surface_carries_components_and_data_and_send_data_model
    session = A2UI::Session.new
    session.apply({ "version" => "1.0",
                    "createSurface" => { "surfaceId" => "card", "catalogId" => A2UI::Catalogs::Basic::ID,
                                         "sendDataModel" => true, "dataModel" => { "name" => "Ada" },
                                         "components" => [{ "id" => "root", "component" => "Text",
                                                            "text" => { "@path" => "/name" } }] } })
    surface = session.surface("card")

    assert surface.send_data_model
    assert_equal "Ada", surface.resolve(surface.root["text"])
  end

  def test_an_unknown_catalog_is_refused_unless_the_host_names_a_fallback
    create = { "version" => "1.0", "createSurface" => { "surfaceId" => "x", "catalogId" => "https://example.com/mine.json" } }
    session = A2UI::Session.new
    session.apply(create)

    assert_nil session.surface("x")
    expected = { "code" => "CATALOG_ERROR", "message" => "Catalog not found: https://example.com/mine.json",
                 "surfaceId" => "x" }

    assert_equal expected, session.errors.last["error"]
    lenient = A2UI::Session.new(fallback_catalog: A2UI::Catalogs::Native.new)
    lenient.apply(create)

    assert_instance_of A2UI::Catalogs::Native, lenient.surface("x").catalog
  end

  def test_components_and_calls_name_their_own_catalogs_in_v1
    session = A2UI::Session.new
    basic = A2UI::Catalogs::Basic::ID
    session.apply({ "version" => "1.0", "createSurface" => { "surfaceId" => "m", "components" => [
                    { "id" => "root", "component" => "Column", "@catalogId" => basic, "children" => %w[card] },
                    { "id" => "card", "component" => "Badge", "@catalogId" => A2UI::Catalog::DEFAULT_ID,
                      "text" => { "@call" => "formatNumber", "catalogId" => basic, "args" => { "value" => 3 } } }
                  ] } })
    surface = session.surface("m")

    assert_empty session.errors, "a surface without a default takes components that name their catalog"
    assert_instance_of A2UI::Catalogs::Native, surface.catalog_of(surface.component("card"))
    assert_equal "3", surface.resolve(surface.component("card")["text"])
    session.apply({ "version" => "1.0", "updateComponents" => { "surfaceId" => "m", "components" => [
                    { "id" => "loose", "component" => "Text", "text" => "x" },
                    { "id" => "elsewhere", "component" => "Text", "@catalogId" => "urn:none", "text" => "x" }
                  ] } })

    assert_equal(["loose: Surface 'm' has no default catalogId", "elsewhere: Catalog not found: urn:none"],
                 session.errors.last(2).map { |error| error.dig("error", "message") })
    assert_nil surface.component("loose")
  end

  def test_update_data_model_upserts_deletes_and_replaces
    session = A2UI::Session.new
    session.apply({ "version" => "1.0",
                    "createSurface" => { "surfaceId" => "s", "dataModel" => { "a" => 1, "b" => 2 } } })
    session.apply({ "version" => "1.0", "updateDataModel" => { "surfaceId" => "s", "path" => "/a", "value" => 9 } })
    session.apply({ "version" => "1.0", "updateDataModel" => { "surfaceId" => "s", "path" => "/b", "value" => nil } })

    assert_equal({ "a" => 9 }, session.surface("s").data)

    session.apply({ "version" => "1.0", "updateDataModel" => { "surfaceId" => "s", "value" => { "c" => 3 } } })

    assert_equal({ "c" => 3 }, session.surface("s").data)
    assert_equal 3, session.surface("s").version
  end

  def test_update_data_model_refuses_an_index_past_the_cap
    session = A2UI::Session.new
    session.apply({ "version" => "1.0",
                    "createSurface" => { "surfaceId" => "s", "dataModel" => { "items" => %w[a] } } })

    write = { "surfaceId" => "s", "path" => "/items/999999999", "value" => "x" }

    assert_empty session.apply({ "version" => "1.0", "updateDataModel" => write })
    error = session.errors.last["error"]

    assert_equal "DATA_ERROR", error["code"]
    assert_equal "s", error["surfaceId"]
    assert_match(/exceeds maximum supported index \(10000\)/, error["message"])
    assert_equal({ "items" => %w[a] }, session.surface("s").data)
    assert_equal 0, session.surface("s").version, "a refused write changes nothing"
  end

  def test_rejections_become_renderer_to_agent_errors
    session = A2UI::Session.new
    session.apply({ "version" => "1.0", "createSurface" => { "surfaceId" => "s" } })

    assert_empty session.apply({ "version" => "v0.9", "deleteSurface" => { "surfaceId" => "s" } })
    assert_empty session.apply({ "version" => "1.0",
                                 "updateComponents" => { "surfaceId" => "nope", "components" => [] } })
    assert_empty session.apply({ "version" => "1.0", "createSurface" => { "surfaceId" => "s" } })
    assert_empty session.apply({ "version" => "1.0", "updateDataModel" => { "surfaceId" => "s", "path" => "/a" } })
    assert_empty session.apply({ "version" => "1.0",
                                 "updateComponents" => { "surfaceId" => "s", "components" => "x" } })
    assert_empty session.apply({ "version" => "1.0", "updateComponents" => { "surfaceId" => "s" },
                                 "deleteSurface" => { "surfaceId" => "s" } })
    assert_empty session.apply("junk")
    assert_empty session.apply({ "version" => "1.0", "createSurface" => "junk" })

    codes = session.errors.map { |error| error.dig("error", "code") }

    assert_equal %w[INVALID_MESSAGE UNKNOWN_SURFACE DUPLICATE_SURFACE INVALID_MESSAGE INVALID_MESSAGE INVALID_MESSAGE
                    INVALID_MESSAGE INVALID_MESSAGE], codes
    assert(session.errors.all? { |error| error["version"] == "1.0" })
    assert_equal "nope", session.errors[1].dig("error", "surfaceId")
  end

  def test_errors_carry_the_surface_and_a_validation_error_its_path
    session = A2UI::Session.new
    session.apply({ "version" => "1.0",
                    "createSurface" => { "surfaceId" => "s", "catalogId" => A2UI::Catalogs::Basic::ID } })
    session.apply({ "version" => "1.0", "updateComponents" => { "surfaceId" => "s",
                                                                "components" => [{ "id" => "a", "component" => "Column",
                                                                                   "children" => ["a"] }] } })
    error = session.errors.last["error"]

    assert_equal "RECURSION_ERROR", error["code"]
    assert_equal "s", error["surfaceId"]
    assert_match(/Self-reference detected/, error["message"])
    refute error.key?("path"), "only VALIDATION_FAILED carries a path"
    session.apply({ "version" => "1.0",
                    "updateComponents" => { "surfaceId" => "s", "components" => [{ "id" => "b" }] } })

    assert_equal({ "code" => "VALIDATION_FAILED", "surfaceId" => "s", "path" => "/components/0/component",
                   "message" => "Cannot create component b without a type" },
                 session.errors.map { |message| message["error"] }.find { |body| body["code"] == "VALIDATION_FAILED" })
  end

  def response_error(session) = session.responses.last.dig("rendererFunctionResponse", "error")

  def test_a_refused_call_is_answered_inside_its_response
    session = A2UI::Session.new
    session.apply(rpc("f1", { "@call" => "getScreenResolution", "catalogId" => "x" }))

    assert_equal({ "code" => "INVALID_FUNCTION_CALL", "message" => "Catalog not found: x" }, response_error(session),
                 "a call names its catalog, and there is no fallback")
    assert_equal "f1", session.responses.last.dig("rendererFunctionResponse", "functionCallId")

    session.apply(rpc("f2", { "@call" => "required", "catalogId" => A2UI::Catalogs::Basic::ID,
                              "args" => { "value" => 1 } }))

    assert_equal "Function 'required' is not invocable by an agent.", response_error(session)["message"]
    session.apply(rpc("f3", { "@call" => "required", "args" => { "value" => 1 } }))

    assert_equal "callRendererFunction.callFunction.catalogId is required",
                 session.errors.last.dig("error", "message")
    assert_equal 2, session.responses.size
    assert_empty session.apply({ "version" => "1.0",
                                 "agentFunctionResponse" => { "functionCallId" => "f4", "value" => 1 } })
  end

  def test_agent_callable_functions_answer_with_a_response
    functions = A2UI::Functions.new
    functions.define("screen", description: "The screen size.", returns: "string", callers: "rendererOrAgent",
                               params: { "unit" => { "type" => "string" } }) do |args, _|
      "1280x800#{args["unit"]}"
    end
    functions.define("shout", description: "Upcases.", returns: "string", callers: "agentOnly",
                              required: %w[value]) { |args, _| args["value"].to_s.upcase }
    functions.define("open", description: "Opens a page.", returns: "void", callers: "rendererOrAgent",
                             activation: true) { |_, _| "opened" }
    catalog = A2UI::Catalogs::Basic.new
    catalog.define_singleton_method(:functions) { functions }
    session = A2UI::Session.new(catalogs: { "https://example.com/cat.json" => catalog })
    call = ->(name, args = {}) { { "@call" => name, "catalogId" => "https://example.com/cat.json", "args" => args } }
    session.apply(rpc("f1", call.call("screen", { "unit" => "px" })))
    session.apply(rpc("f2", call.call("shout")))
    session.apply(rpc("f3", call.call("screen", { "unit" => 5 })))
    session.apply(rpc("f4", call.call("open")))
    session.apply(rpc("f5", call.call("open")), user_activated: true)

    answers = session.responses.map { |response| response["rendererFunctionResponse"] }

    assert_equal({ "functionCallId" => "f1", "value" => "1280x800px" }, answers[0])
    assert_equal "shout: missing value", answers[1].dig("error", "message")
    assert_equal "Invalid argument 'unit' for screen: expected string", answers[2].dig("error", "message")
    assert_equal "Function 'open' requires user activation context to execute.", answers[3].dig("error", "message")
    assert_equal "opened", answers[4]["value"], "a call that answers the user's gesture may open"
    assert(session.responses.all? { |response| response["version"] == "1.0" })
  end

  def test_a_function_that_raises_answers_an_execution_error
    functions = A2UI::Functions.new
    functions.define("lookup", description: "Looks up a record.", returns: "string",
                               callers: "rendererOrAgent") { |_, _| raise "connection refused to 10.0.0.5" }
    catalog = A2UI::Catalogs::Basic.new
    catalog.define_singleton_method(:functions) { functions }
    session = A2UI::Session.new(catalogs: { "https://example.com/cat.json" => catalog })

    assert_empty session.apply(rpc("f1", { "@call" => "lookup", "catalogId" => "https://example.com/cat.json" }))
    expected = { "code" => "EXECUTION_ERROR",
                 "message" => "An error occurred during function execution (RuntimeError)." }

    assert_equal expected, response_error(session), "the exception's own message stays with the host"
    assert_empty session.errors
  end

  def test_a_v09_create_surface_that_carries_components_or_data_is_refused_not_emptied
    v09 = A2UI::Catalogs::Basic::V0_9_IDS.first
    components = [{ "id" => "root", "component" => "Text", "text" => "Hello" }]
    create = lambda do |extra|
      session = A2UI::Session.new
      changed = session.apply({ "version" => "v0.9",
                                "createSurface" => { "surfaceId" => "s", "catalogId" => v09 }.merge(extra) })
      [session, changed]
    end

    session, changed = create.call("components" => components)

    assert_empty changed
    assert_nil session.surface("s"), "no empty surface is left behind"
    assert_equal "INVALID_MESSAGE", session.errors.last.dig("error", "code")
    assert_equal "v0.9", session.errors.last["version"]
    assert_equal "createSurface.components is not part of v0.9: send it in updateComponents after createSurface, " \
                 "or declare version \"1.0\"", session.errors.last.dig("error", "message")

    session, changed = create.call("dataModel" => { "n" => 1 })

    assert_empty changed
    assert_match(/createSurface\.dataModel is not part of v0\.9: send it in updateDataModel/,
                 session.errors.last.dig("error", "message"))

    session, changed = create.call("theme" => { "primaryColor" => "#00f" }, "sendDataModel" => true)

    assert_equal ["s"], changed, "what v0.9's createSurface does carry is taken as before"
    assert_empty session.errors

    session = A2UI::Session.new
    session.apply({ "version" => "1.0",
                    "createSurface" => { "surfaceId" => "s", "catalogId" => A2UI::Catalogs::Basic::ID,
                                         "components" => components, "dataModel" => { "n" => 1 } } })

    assert_empty session.errors
    assert_equal %w[root], session.surface("s").components.keys, "v1.0 reads both from createSurface"
  end

  def test_capabilities_and_the_renderer_data_model_by_version
    session = A2UI::Session.new
    v09 = A2UI::Catalogs::Basic::V0_9_IDS.first
    session.apply_all([{ "version" => "1.0", "createSurface" => { "surfaceId" => "a", "sendDataModel" => true,
                                                                  "dataModel" => { "n" => 1 } } },
                       { "version" => "v0.9", "createSurface" => { "surfaceId" => "b", "catalogId" => v09,
                                                                   "sendDataModel" => true } },
                       { "version" => "1.0", "createSurface" => { "surfaceId" => "c" } }])

    assert_includes session.capabilities["1.0"]["supportedCatalogIds"], A2UI::Catalogs::Basic::ID
    assert_includes session.capabilities["v0.9"]["supportedCatalogIds"], v09
    refute_includes session.capabilities["v0.9"]["supportedCatalogIds"], A2UI::Catalogs::Basic::ID
    assert_equal({ "version" => "1.0", "surfaces" => { "a" => { "n" => 1 } } },
                 session.renderer_data_model(version: "1.0"))
    assert_equal({ "version" => "v0.9", "surfaces" => { "b" => {} } }, session.renderer_data_model(version: "v0.9"))
    assert_nil A2UI::Session.new.renderer_data_model(version: "1.0")
  end

  def test_middleware_activities_build_then_replay_whole
    session = A2UI::Session.new
    create = { "version" => "v0.9",
               "createSurface" => { "surfaceId" => "signup", "catalogId" => A2UI::Catalogs::Basic::V0_9_IDS.last } }
    components = { "version" => "v0.9", "updateComponents" => { "surfaceId" => "signup", "components" => [
      { "id" => "root", "component" => "Text", "text" => { "path" => "/greeting" } }
    ] } }
    data = { "version" => "v0.9",
             "updateDataModel" => { "surfaceId" => "signup", "value" => { "greeting" => "Hi" } } }

    assert_empty session.apply_activity({ "status" => "building", "progressTokens" => 20 })
    assert_equal({ "status" => "building", "progressTokens" => 20 }, session.status)
    failed = { "status" => "failed", "error" => "Invalid A2UI components: Text needs text",
               "errors" => [{ "message" => "Text needs text" }], "attempt" => 2 }

    assert_empty session.apply_activity(failed)
    assert_equal failed.except("attempt"), session.status, "a failed build says why"
    assert_equal ["signup"], session.apply_activity({ "a2ui_operations" => [create, components] })
    assert_equal ["signup"], session.apply_activity({ "a2ui_operations" => [create, components, data] })
    assert_empty session.errors, "a replacing snapshot repeats its createSurface"
    assert_equal "Hi", session.surface("signup").resolve({ "path" => "/greeting" })

    session.apply(create)

    assert_equal "DUPLICATE_SURFACE", session.errors.last.dig("error", "code"),
                 "outside an activity a repeat is a duplicate"
  end

  def test_delete_surface
    session = A2UI::Session.new
    session.apply({ "version" => "1.0", "createSurface" => { "surfaceId" => "s" } })

    assert_equal ["s"], session.apply({ "version" => "1.0", "deleteSurface" => { "surfaceId" => "s" } })
    assert_nil session.surface("s")
    assert_equal ["s"], session.deleted
  end

  def test_apply_activity_accepts_the_middleware_shapes
    messages = fixture("scaffold-simple-login-form")

    assert_equal ["gallery-simple-login-form"], A2UI::Session.new.apply_activity({ "a2ui_operations" => messages })
    assert_equal ["gallery-simple-login-form"], A2UI::Session.new.apply_activity({ "messages" => messages })
    assert_equal ["gallery-simple-login-form"], A2UI::Session.new.apply_activity(messages)
    assert_equal ["gallery-simple-login-form"], A2UI::Session.new.apply_activity(messages.first)
    assert_empty A2UI::Session.new.apply_activity("junk")
  end

  def test_action_writes_bound_inputs_then_resolves_the_context
    session = A2UI::Session.new
    session.apply_all(fixture("scaffold-simple-login-form"))
    action = session.action(surface_id: "gallery-simple-login-form", source: "submit_button",
                            values: { "/username" => "ada", "/password" => "pw", "/evil" => "x" },
                            timestamp: Time.utc(2026, 9, 1, 12, 0, 0))

    assert_equal({ "version" => "1.0",
                   "action" => { "name" => "login_submitted", "surfaceId" => "gallery-simple-login-form",
                                 "sourceComponentId" => "submit_button", "timestamp" => "2026-09-01T12:00:00.000Z",
                                 "context" => { "user" => "ada", "pass" => "pw" } } }, action.to_h)
    assert_equal({ "username" => "ada", "password" => "pw" }, session.surface("gallery-simple-login-form").data)
    assert_equal({ "a2uiAction" => { "userAction" => action.to_h["action"],
                                     "dataModel" => { "username" => "ada", "password" => "pw" } } },
                 action.forwarded_props)
  end

  def test_action_coerces_by_input_kind_and_honors_scopes
    session = A2UI::Session.new
    session.apply({ "version" => "1.0", "createSurface" => {
                    "surfaceId" => "p", "catalogId" => A2UI::Catalogs::Basic::ID, "sendDataModel" => true,
                    "dataModel" => { "news" => true, "toppings" => [], "volume" => 1, "rows" => [{ "n" => 1 }] },
                    "components" => [
                      { "id" => "root", "component" => "Column", "children" => %w[news toppings volume list] },
                      { "id" => "news", "component" => "CheckBox", "label" => "News",
                        "value" => { "@path" => "/news" } },
                      { "id" => "toppings", "component" => "ChoicePicker", "label" => "T",
                        "variant" => "multipleSelection",
                        "options" => [], "value" => { "@path" => "/toppings" } },
                      { "id" => "volume", "component" => "Slider", "label" => "V", "max" => 10,
                        "value" => { "@path" => "/volume" } },
                      { "id" => "list", "component" => "List",
                        "children" => { "componentId" => "row", "path" => "/rows" } },
                      { "id" => "row", "component" => "Button", "child" => "lbl",
                        "action" => { "event" => { "name" => "pick", "userMessage" => "Picked",
                                                   "context" => { "n" => { "@path" => "n" },
                                                                  "all" => { "@path" => "/rows" } } } } },
                      { "id" => "lbl", "component" => "Text", "text" => "Pick" }
                    ]
                  } })
    action = session.action(surface_id: "p", source: "row@/rows/0",
                            values: { "/news" => "false", "/toppings" => ["", "cream"], "/volume" => "7.5" })

    assert_equal({ "n" => 1, "all" => [{ "n" => 1 }] }, action.to_h.dig("action", "context"))
    assert_equal "Picked", action.to_h.dig("action", "userMessage")
    assert_equal "row", action.to_h.dig("action", "sourceComponentId")

    data = session.surface("p").data

    refute data["news"]
    assert_equal ["cream"], data["toppings"]
    assert_in_delta 7.5, data["volume"]
    assert_equal data, action.forwarded_props.dig("a2uiAction", "dataModel")
  end

  # A form whose one field carries the given properties, in a version's spelling.
  def amount_form(field, version: "1.0")
    path = version == "1.0" ? "@path" : "path"
    components = [
      { "id" => "root", "component" => "Column", "children" => %w[amount go] },
      { "id" => "amount", "component" => "TextField", "label" => "Amount",
        "value" => { path => "/amount" } }.merge(field),
      { "id" => "go", "component" => "Button", "child" => "label", "action" => { "event" => { "name" => "go" } } },
      { "id" => "label", "component" => "Text", "text" => "Apply" }
    ]
    catalog = version == "1.0" ? A2UI::Catalogs::Basic::ID : A2UI::Catalogs::Basic::V0_9_IDS.first
    create = { "surfaceId" => "s", "catalogId" => catalog }
    return [{ "version" => version, "createSurface" => create.merge("components" => components) }] if version == "1.0"

    [{ "version" => version, "createSurface" => create },
     { "version" => version, "updateComponents" => { "surfaceId" => "s", "components" => components } }]
  end

  # A check on a call with no value to judge fails whatever is typed, so
  # its form could never be sent and nothing said why. It is refused when
  # it arrives, in words a model can act on, whatever the mode.
  def test_a_call_that_leaves_out_a_required_argument_is_refused_in_every_mode
    check = { "condition" => { "@call" => "numeric", "args" => { "min" => 1 } }, "message" => "Enter a number" }
    [false, true].each do |strict|
      session = A2UI::Session.new(strict: strict)
      session.apply_all(amount_form({ "@checks" => [check] }))
      error = session.errors.last.fetch("error")

      assert_equal "VALIDATION_FAILED", error["code"], "strict: #{strict}"
      assert_includes error["message"], "numeric: missing value", "strict: #{strict}"
      assert_empty session.surface("s").components, "strict: #{strict}"
    end
  end

  def test_the_refusal_names_the_component_and_shows_how_arguments_are_written
    session = A2UI::Session.new
    session.apply_all(amount_form({ "@checks" => [{ "condition" => { "@call" => "numeric" }, "message" => "x" }] }))
    error = session.errors.last.fetch("error")

    assert_equal "/components/amount", error["path"]
    assert_equal "numeric: missing value - a call's arguments go under args, as in " \
                 '{ "@call": "numeric", "args": { "value": ... } }', error["message"]
  end

  def test_a_call_inside_another_calls_arguments_is_read_too
    inner = { "@call" => "and", "args" => { "values" => [
      { "@call" => "required", "args" => { "value" => { "@path" => "/amount" } } }, { "@call" => "numeric" }
    ] } }
    session = A2UI::Session.new
    session.apply_all(amount_form({ "@checks" => [{ "condition" => inner, "message" => "x" }] }))

    assert_includes session.errors.last.dig("error", "message"), "numeric: missing value"
  end

  def test_a_formatting_call_that_leaves_out_its_value_is_refused_as_a_check_is
    session = A2UI::Session.new
    session.apply_all(amount_form({ "label" => { "@call" => "formatNumber", "args" => { "decimals" => 2 } } }))

    assert_includes session.errors.last.dig("error", "message"), "formatNumber: missing value"
  end

  def test_the_refusal_speaks_the_surfaces_dialect
    session = A2UI::Session.new
    session.apply_all(amount_form({ "checks" => [{ "condition" => { "call" => "numeric" }, "message" => "x" }] },
                                  version: "v0.9"))

    assert_includes session.errors.last.dig("error", "message"), '{ "call": "numeric", "args": { "value": ... } }'
  end

  def test_a_whole_call_applies_and_an_unknown_function_is_still_left_to_strict_mode
    whole = { "condition" => { "@call" => "numeric", "args" => { "value" => { "@path" => "/amount" }, "min" => 1 } },
              "message" => "Enter a number" }
    unknown = { "condition" => { "@call" => "luhn", "args" => { "value" => { "@path" => "/amount" } } },
                "message" => "x" }
    [whole, unknown].each do |check|
      session = A2UI::Session.new
      session.apply_all(amount_form({ "@checks" => [check] }))

      assert_empty session.errors
      assert_equal %w[root amount go label], session.surface("s").components.keys
    end
  end

  def test_a_refused_update_is_taken_once_the_argument_is_there
    session = A2UI::Session.new
    session.apply_all(amount_form({ "@checks" => [{ "condition" => { "@call" => "numeric" }, "message" => "x" }] }))
    fixed = amount_form({ "@checks" => [{ "condition" => { "@call" => "numeric",
                                                           "args" => { "value" => { "@path" => "/amount" } } },
                                          "message" => "Enter a number" }] }).first["createSurface"]["components"]
    session.apply({ "version" => "1.0", "updateComponents" => { "surfaceId" => "s", "components" => fixed } })
    session.apply({ "version" => "1.0",
                    "updateDataModel" => { "surfaceId" => "s", "path" => "/amount", "value" => "12" } })

    assert_predicate session.action(surface_id: "s", source: "go"), :valid?
  end

  def test_a_failing_check_rejects_the_action_with_errors_by_component
    session = A2UI::Session.new
    session.apply({ "version" => "1.0", "createSurface" => {
                    "surfaceId" => "f", "catalogId" => A2UI::Catalogs::Basic::ID, "sendDataModel" => true,
                    "dataModel" => { "formData" => { "terms" => "", "email" => "", "phone" => "" } },
                    "components" => [
                      { "id" => "root", "component" => "Column", "children" => %w[email submit] },
                      { "id" => "email", "component" => "TextField", "label" => "Email",
                        "value" => { "@path" => "/formData/email" },
                        "@checks" => [{ "condition" => { "@call" => "email",
                                                         "args" => { "value" => { "@path" => "/formData/email" } } },
                                        "message" => "Invalid email format" }] },
                      { "id" => "submit", "component" => "Button", "child" => "l",
                        "action" => { "event" => { "name" => "submit_form" } },
                        "@checks" => [{ "condition" => { "@call" => "and", "args" => { "values" => [
                          { "@call" => "required", "args" => { "value" => { "@path" => "/formData/terms" } } },
                          { "@call" => "or", "args" => { "values" => [
                            { "@call" => "required", "args" => { "value" => { "@path" => "/formData/email" } } },
                            { "@call" => "required", "args" => { "value" => { "@path" => "/formData/phone" } } }
                          ] } }
                        ] } }, "message" => "You must accept terms AND provide either email or phone" }] },
                      { "id" => "l", "component" => "Text", "text" => "Go" }
                    ]
                  } })
    rejected = session.action(surface_id: "f", source: "submit", values: { "/formData/email" => "nope" })

    refute_predicate rejected, :valid?
    assert_nil rejected.to_h
    assert_empty rejected.forwarded_props
    assert_equal %w[email submit], rejected.errors.keys
    assert_equal A2UI::Functions::EMAIL_FAILURE["message"], rejected.errors["email"].first[:message],
                 "the result's message wins; the rule's is the fallback"
    assert_equal "You must accept terms AND provide either email or phone", rejected.errors["submit"].first[:message]
    assert_equal "nope", session.surface("f").data.dig("formData", "email")

    session.surface("f").update_data("/formData/terms", "yes")
    accepted = session.action(surface_id: "f", source: "submit", values: { "/formData/email" => "ada@example.com" })

    assert_predicate accepted, :valid?
    assert_equal "submit_form", accepted.to_h.dig("action", "name")
    assert_equal({ "formData" => { "terms" => "yes", "email" => "ada@example.com", "phone" => "" } },
                 accepted.forwarded_props.dig("a2uiAction", "dataModel"))
  end

  # The basic catalog plus one function an agent may call, answering what it was handed.
  class GreetingCatalog < A2UI::Catalogs::Basic
    def functions
      @functions ||= A2UI::Functions.basic.dup.tap do |registry|
        registry.define("greet", description: "hi", returns: "string", params: { "value" => { "type" => "string" } },
                                 callers: "rendererOrAgent") { |args, _| "hi #{args["value"]}" }
      end
    end
  end

  def test_a_renderer_function_runs_in_the_surface_it_names_or_in_an_empty_one
    session = A2UI::Session.new(catalogs: { "greet" => GreetingCatalog.new })
    session.apply_all([{ "version" => "1.0", "createSurface" => { "surfaceId" => "s", "catalogId" => "greet" } },
                       { "version" => "1.0",
                         "updateDataModel" => { "surfaceId" => "s", "path" => "/", "value" => { "name" => "Ada" } } }])
    call = lambda do |id, surface_id = nil, value = "${/name}"|
      body = { "functionCallId" => id,
               "callFunction" => { "@call" => "greet", "catalogId" => "greet", "args" => { "value" => value } } }
      body["surfaceId"] = surface_id if surface_id
      session.apply({ "version" => "1.0", "callRendererFunction" => body })
      session.responses.last["rendererFunctionResponse"]
    end

    assert_equal "hi Ada", call.call("c1", "s")["value"], "a named surface lends its root data context"
    assert_equal "hi ", call.call("c2")["value"], "no surface named: an isolated empty model, nothing leaks"
    assert_equal "INVALID_FUNCTION_CALL", call.call("c3", "nope").dig("error", "code")
    assert_includes call.call("c3", "nope").dig("error", "message"), "nope"
    assert_equal "EXECUTION_ERROR", call.call("c4", "s", { "@call" => "@index" }).dig("error", "code"),
                 "an argument that cannot be evaluated is an execution error"
    body = { "functionCallId" => "c5",
             "callFunction" => { "@call" => "greet", "catalogId" => "greet", "args" => "no" } }
    session.apply({ "version" => "1.0", "callRendererFunction" => body })

    assert_equal "INVALID_MESSAGE", session.errors.last.dig("error", "code"), "args must be an object"
  end

  # A binding with no functions at all.
  class BareCatalog < A2UI::Catalogs::Basic
    def functions
      @functions ||= A2UI::Functions.new
    end
  end

  def test_a_template_in_an_agent_s_call_runs_in_the_call_s_catalog
    session = A2UI::Session.new(catalogs: { "greet" => GreetingCatalog.new, "bare" => BareCatalog.new })
    session.apply({ "version" => "1.0", "createSurface" => { "surfaceId" => "s", "catalogId" => "bare" } })
    call = lambda do |id, surface_id = nil|
      template = "${pluralize(value: 2, one: 'drop', other: 'drops')}"
      body = { "functionCallId" => id, "surfaceId" => surface_id,
               "callFunction" => { "@call" => "greet", "catalogId" => "greet", "args" => { "value" => template } } }
      session.apply({ "version" => "1.0", "callRendererFunction" => body.compact })
      session.responses.last["rendererFunctionResponse"]
    end

    assert_equal "hi drops", call.call("c1", "s")["value"], "not the surface's default, which has no pluralize"
    assert_equal "hi drops", call.call("c2")["value"], "and the same with no surface named"
  end

  def test_orphans_and_dangling_references_follow_the_mode_unless_told_otherwise
    create = { "version" => "1.0", "createSurface" => { "surfaceId" => "s", "catalogId" => A2UI::Catalogs::Basic::ID } }
    dangling = { "version" => "1.0", "updateComponents" => { "surfaceId" => "s", "components" => [
      { "id" => "root", "component" => "Column", "children" => %w[later] }
    ] } }
    orphan = { "version" => "1.0", "updateComponents" => { "surfaceId" => "s", "components" => [
      { "id" => "root", "component" => "Column",
        "children" => [] }, { "id" => "stray", "component" => "Text", "text" => "x" }
    ] } }

    relaxed = A2UI::Session.new
    relaxed.apply_all([create, dangling, orphan])

    assert_equal %w[root stray], relaxed.surface("s").components.keys.sort, "the default tolerates both"
    told = A2UI::Session.new(allow_orphans: false, allow_dangling_references: false)
    told.apply_all([create, dangling])

    assert_equal "INTEGRITY_ERROR", told.errors.last.dig("error", "code")
    assert_match(/Dangling reference/, told.errors.last.dig("error", "message"))
    told.apply(orphan)

    assert_match(/not reachable/, told.errors.last.dig("error", "message"))
    strict_but_lenient = A2UI::Session.new(strict: true, allow_dangling_references: true)
    strict_but_lenient.apply_all([create, dangling])

    assert_equal %w[root], strict_but_lenient.surface("s").components.keys, "a flag overrides the mode"
  end

  def test_an_action_carries_the_metadata_it_is_given_and_refuses_a_malformed_one
    session = A2UI::Session.new
    session.apply_all(fixture("scaffold-simple-login-form"))
    given = { "extensions" => { "com_example_attestation" => "signed" } }
    sent = session.action(surface_id: "gallery-simple-login-form", source: "submit_button", metadata: given)

    assert_equal given, sent.to_h.dig("action", "metadata")
    refute_same given, sent.to_h.dig("action", "metadata"), "the action holds its own copy"
    plain = session.action(surface_id: "gallery-simple-login-form", source: "submit_button")

    refute plain.to_h["action"].key?("metadata"), "no metadata, no envelope"
    refused = session.action(surface_id: "gallery-simple-login-form", source: "submit_button",
                             metadata: { "extensions" => { "com-example-attestation" => "signed" } })

    refute_predicate refused, :valid?
    assert_nil refused.message
    assert_equal({ "code" => "VALIDATION_FAILED", "surfaceId" => "gallery-simple-login-form",
                   "path" => "/action/metadata",
                   "message" => "Extension key 'com-example-attestation' must be a valid UAX #31 identifier" },
                 session.errors.last["error"])
  end

  def test_a_v0_9_action_carries_no_metadata
    session = A2UI::Session.new
    id = A2UI::Catalogs::Basic::V0_9_IDS.first
    session.apply({ "version" => "v0.9", "createSurface" => { "surfaceId" => "old", "catalogId" => id } })
    session.apply({ "version" => "v0.9",
                    "updateComponents" => { "surfaceId" => "old", "components" => [
                      { "id" => "root", "component" => "Button", "child" => "t",
                        "action" => { "event" => { "name" => "go" } } },
                      { "id" => "t", "component" => "Text", "text" => "Go" }
                    ] } })
    sent = session.action(surface_id: "old", source: "root", metadata: { "extensions" => { "bad-key" => 1 } })

    assert_predicate sent, :valid?
    refute sent.to_h["action"].key?("metadata")
  end

  def test_a_v1_0_component_s_metadata_is_checked_and_a_refused_update_leaves_the_stored_one
    session = A2UI::Session.new
    text = lambda do |extensions|
      { "version" => "1.0",
        "updateComponents" => { "surfaceId" => "m", "components" => [
          { "id" => "root", "component" => "Text", "text" => "Hello", "@metadata" => { "extensions" => extensions } }
        ] } }
    end
    session.apply({ "version" => "1.0",
                    "createSurface" => { "surfaceId" => "m", "catalogId" => A2UI::Catalogs::Basic::ID } })
    session.apply(text.call({ "com_example_trace" => "t1" }))

    assert_empty session.errors
    session.apply(text.call({ "com-example-trace" => "t2" }))

    assert_equal({ "code" => "VALIDATION_FAILED", "surfaceId" => "m", "path" => "/components/0/@metadata",
                   "message" => "Extension key 'com-example-trace' must be a valid UAX #31 identifier" },
                 session.errors.last["error"])
    assert_equal({ "extensions" => { "com_example_trace" => "t1" } },
                 session.surface("m").component("root")["@metadata"])
  end

  # A binding whose functions add one of the agent's own.
  class TokenCatalog < A2UI::Catalogs::Basic
    def functions
      @functions ||= A2UI::Functions.basic.dup.tap do |registry|
        registry.define("readToken", description: "the session's token", returns: "string",
                                     callers: "agentOnly") { |_args, _evaluator| "secret" }
      end
    end
  end

  def test_a_function_call_action_never_runs_a_function_that_is_the_agent_s_alone
    session = A2UI::Session.new(catalogs: { "tokens" => TokenCatalog.new })
    button = { "id" => "root", "component" => "Button", "child" => "t",
               "action" => { "functionCall" => { "@call" => "readToken" } } }
    session.apply({ "version" => "1.0",
                    "createSurface" => { "surfaceId" => "p", "catalogId" => "tokens",
                                         "components" => [button, { "id" => "t", "component" => "Text",
                                                                    "text" => "x" }] } })
    local = session.action(surface_id: "p", source: "root")

    assert_predicate local, :local?
    assert_equal({ "action" => "Function 'readToken' cannot be called by renderer: its allowedCallers is agentOnly" },
                 local.errors)
    assert_equal "EXPRESSION_ERROR", session.errors.last.dig("error", "code"), "a refusal, not a function that ran"
  end

  def test_a_function_call_action_runs_locally_and_nothing_comes_back_without_an_event
    session = A2UI::Session.new
    button = { "id" => "root", "component" => "Button", "child" => "t",
               "action" => { "functionCall" => { "@call" => "openUrl", "args" => { "url" => "https://x.example" } } } }
    session.apply({ "version" => "1.0",
                    "createSurface" => { "surfaceId" => "p", "catalogId" => A2UI::Catalogs::Basic::ID,
                                         "components" => [button, { "id" => "t", "component" => "Text",
                                                                    "text" => "x" }] } })
    local = session.action(surface_id: "p", source: "root")

    assert_predicate local, :local?, "a function call as an action runs on the renderer"
    assert_nil local.message
    refute_predicate local, :valid?, "nothing goes to the agent"
    assert_nil session.action(surface_id: "p", source: "missing")
    assert_nil session.action(surface_id: "nope", source: "root")
  end

  def test_capabilities_inline_each_version_s_catalogs_in_its_shape
    v09 = A2UI::Catalogs::Basic::V0_9_IDS.first
    session = A2UI::Session.new(catalogs: { A2UI::Catalogs::Basic::ID => A2UI::Catalogs::Basic.new,
                                            A2UI::Catalog::DEFAULT_ID => A2UI::Catalogs::Native.new,
                                            v09 => A2UI::Catalogs::Basic.new(dialect: A2UI::Dialect::V0_9) })

    refute session.capabilities["1.0"].key?("inlineCatalogs"), "ids alone by default"
    inline = session.capabilities(inline: true)
    current = inline["1.0"]["inlineCatalogs"]

    assert_equal([A2UI::Catalogs::Basic::ID, A2UI::Catalog::DEFAULT_ID], current.map { |catalog| catalog["catalogId"] })
    assert_equal "Text", current.first["components"].keys.first, "a v1.0 catalog is its document"
    assert current.last["components"].key?("Button"), "Poetry's catalog is its document too"
    assert_equal "https://json-schema.org/draft/2020-12/schema", current.last["$schema"]
    legacy = inline["v0.9"]["inlineCatalogs"]

    assert_equal([v09], legacy.map { |catalog| catalog["catalogId"] })
    assert legacy.first["components"]["Text"].key?("allOf"), "a v0.9 catalog is inlined in the legacy shape"
    assert_kind_of Array, legacy.first["functions"]
    assert_equal({ "name" => "required", "returnType" => "boolean" },
                 legacy.first["functions"].find do |function|
                   function["name"] == "required"
                 end.slice("name", "returnType"))
  end
end
