# frozen_string_literal: true

require "test_helper"

# A component's envelope per protocol version: v1.0's `@` keys, the bare
# keys of v1.0's earlier drafts while agents move over, a catalog's own
# properties of those names, and v0.9's bare keys.
class EnvelopeTest < Minitest::Test
  A2UI = Poetry::Agent::A2UI
  Envelope = A2UI::Envelope
  V1 = A2UI::Dialect::V1_0
  V09 = A2UI::Dialect::V0_9
  BASIC = A2UI::Catalogs::Basic::ID
  BASIC_V0_9 = A2UI::Catalogs::Basic::V0_9_IDS.first

  # A binding over a catalog document, rendering as the basic catalog does.
  class Documented < A2UI::Catalogs::Basic
    attr_reader :document

    def initialize(components, dialect: A2UI::Dialect::V1_0, defs: {})
      super(dialect: dialect)
      @document = { "components" => components, "$defs" => defs }
    end
  end

  REQUIRED = { "condition" => { "@call" => "required", "args" => { "value" => { "@path" => "/email" } } },
               "message" => "Email is required." }.freeze

  def field(**envelope)
    { "id" => "root", "component" => "TextField", "label" => "Email", "value" => { "@path" => "/email" } }
      .merge(envelope.transform_keys(&:to_s))
  end

  def session(components, strict: false, catalogs: A2UI.catalogs, catalog_id: BASIC)
    A2UI::Session.new(catalogs: catalogs, strict: strict).tap do |held|
      created = { "surfaceId" => "s", "catalogId" => catalog_id, "dataModel" => { "email" => "" } }.compact
      held.apply({ "version" => "1.0", "createSurface" => created.merge("components" => components) })
    end
  end

  def messages(session)
    session.errors.map { |error| error.dig("error", "message") }
  end

  def failed(surface)
    surface.failures.transform_values { |failures| failures.map { |failure| failure[:message] } }
  end

  def test_the_dialect_names_each_version_s_envelope_keys
    assert_equal %w[@catalogId @accessibility @metadata @checks], V1.envelope_keys
    assert_equal %w[accessibility checks], V09.envelope_keys
    assert_equal %w[accessibility checks], A2UI::Dialect::V0_9_1.envelope_keys
    assert_equal "@checks", V1.envelope_key("checks")
    assert_equal "checks", V09.envelope_key("checks")
    assert_nil V09.envelope_key("metadata"), "v0.9 has no component metadata"
    assert_nil V09.envelope_key("catalogId"), "nor a component's own catalog"
    assert_nil V1.envelope_key("id")
  end

  def test_the_dialect_reads_a_member_from_its_version_s_key
    component = { "id" => "f", "component" => "TextField", "checks" => [1], "@checks" => [2], "@metadata" => {},
                  "@catalogId" => "c", "label" => "x" }

    assert_equal [2], V1.envelope(component, "checks")
    assert_equal [1], V09.envelope(component, "checks")
    assert_nil V09.envelope(component, "metadata")
    assert_equal %w[checks @checks label], V1.dynamic(component).keys, "the catalog id and the metadata hold no calls"
    assert_equal %w[checks @checks @metadata @catalogId label], V09.dynamic(component).keys
  end

  def test_a_v1_0_surface_reads_the_at_keys_in_either_mode
    [false, true].each do |strict|
      held = session([field("@checks": [REQUIRED], "@accessibility": { "label" => "Work email" },
                            "@metadata": { "extensions" => { "com_example_field" => "email" } })], strict: strict)
      surface = held.surface("s")

      assert_empty held.errors, "strict: #{strict}"
      assert_equal({ "root" => ["Email is required."] }, failed(surface))
      assert_equal %w[root], surface.program["checks"].keys
    end
  end

  def test_a_bare_key_from_the_earlier_drafts_is_kept_under_its_at_key
    [false, true].each do |strict|
      held = session([field(checks: [REQUIRED], accessibility: { "label" => "Work email" },
                            metadata: { "extensions" => { "com_example_field" => "email" } })], strict: strict)
      surface = held.surface("s")

      assert_empty held.errors, "strict: #{strict}"
      assert_equal %w[id component label value @checks @accessibility @metadata], surface.root.keys
      assert_equal({ "root" => ["Email is required."] }, failed(surface))
      assert_equal({ "extensions" => { "com_example_field" => "email" } },
                   surface.to_h["components"].first["@metadata"])
    end
  end

  def test_both_spellings_of_one_member_are_refused
    [false, true].each do |strict|
      held = session([field("@checks": [REQUIRED], checks: [REQUIRED])], strict: strict)
      error = held.errors.last.fetch("error")

      assert_equal "VALIDATION_FAILED", error["code"], "strict: #{strict}"
      assert_equal "/components/0", error["path"]
      assert_equal "root: 'checks' and '@checks' are both given: v1.0 writes '@checks', and TextField declares " \
                   "no 'checks' property of its own", error["message"]
      assert_empty held.surface("s").components
    end
  end

  def test_a_catalog_s_own_property_of_an_envelope_name_stays_a_property
    paging = { "type" => "object", "properties" => { "page" => { "type" => "number" } },
               "additionalProperties" => false }
    table = { "type" => "object", "required" => %w[component metadata],
              "properties" => { "metadata" => paging, "catalogId" => { "type" => "string" },
                                "accessibility" => { "type" => "string" },
                                "checks" => { "type" => "array", "items" => { "type" => "string" } } } }
    component = { "id" => "root", "component" => "Table", "metadata" => { "page" => 2 }, "catalogId" => "not-a-catalog",
                  "accessibility" => "compact", "checks" => ["non_empty"],
                  "@metadata" => { "extensions" => { "com_example_vendor" => "acme" } },
                  "@accessibility" => { "label" => "Revenue" } }
    [false, true].each do |strict|
      held = session([component], strict: strict, catalogs: { "tables" => Documented.new({ "Table" => table }) },
                                  catalog_id: "tables")
      surface = held.surface("s")

      assert_empty held.errors, "strict: #{strict}"
      assert_equal component, surface.root, "nothing moves: the bare names are the catalog's here"
      assert_equal "tables", surface.catalog_id
      assert_empty surface.failures, "its own checks are not check rules"
    end
  end

  def test_a_bare_catalog_id_routes_unless_the_default_catalog_declares_it
    plain = { "type" => "object", "properties" => { "text" => { "type" => "string" } } }
    owning = { "type" => "object", "properties" => { "text" => { "type" => "string" },
                                                     "catalogId" => { "type" => "integer" } } }
    catalogs = { "main" => Documented.new({ "Label" => plain, "Tagged" => owning }),
                 "other" => Documented.new({ "Label" => owning }) }
    held = session([{ "id" => "root", "component" => "Label", "text" => "Hi", "catalogId" => "other" }],
                   catalogs: catalogs, catalog_id: "main", strict: true)
    surface = held.surface("s")

    assert_empty held.errors, "the routing id is not judged as the other catalog's own integer catalogId"
    assert_equal({ "id" => "root", "component" => "Label", "text" => "Hi", "@catalogId" => "other" }, surface.root)
    assert_same catalogs["other"], surface.catalog_of(surface.root)
    held = session([{ "id" => "root", "component" => "Tagged", "text" => "Hi", "catalogId" => 7 }],
                   catalogs: catalogs, catalog_id: "main", strict: true)

    assert_empty held.errors
    assert_equal 7, held.surface("s").root["catalogId"], "a declared catalogId is the component's property"
    assert_same catalogs["main"], held.surface("s").catalog_of(held.surface("s").root)
  end

  def test_a_catalog_id_that_is_not_a_string_is_refused_in_either_spelling
    text = { "id" => "root", "component" => "Text", "text" => "Hi" }
    [{ "@catalogId" => nil }, { "catalogId" => nil }, { "@catalogId" => 3 }].each do |named|
      held = session([text.merge(named)])
      error = held.errors.last.fetch("error")

      assert_equal %w[VALIDATION_FAILED /components/0], error.values_at("code", "path"), named.inspect
      assert_equal "root: @catalogId must be a string", error["message"]
    end
    held = session([text.merge("@catalogId" => "urn:none")])

    assert_equal ["root: Catalog not found: urn:none"], messages(held)
    assert_equal "CATALOG_ERROR", held.errors.last.dig("error", "code")
  end

  def test_a_component_s_metadata_is_judged_under_the_key_it_is_kept_under
    held = session([{ "id" => "root", "component" => "Text", "text" => "Hi",
                      "metadata" => { "extensions" => { "com-example" => 1 } } }])

    assert_equal({ "code" => "VALIDATION_FAILED", "surfaceId" => "s", "path" => "/components/0/@metadata",
                   "message" => "Extension key 'com-example' must be a valid UAX #31 identifier" },
                 held.errors.last["error"])
    held = session([{ "id" => "root", "component" => "Text", "text" => "Hi", "@metadata" => { "trace" => 1 } }])

    assert_equal ["root: @metadata holds only 'extensions', not 'trace'"], messages(held)
  end

  def test_what_only_restates_the_envelope_is_not_a_component_s_own
    common = "common_types.json#/$defs/"
    restated = { "id" => { "type" => "string" }, "catalogId" => { "type" => "string" },
                 "metadata" => { "type" => "object", "properties" => { "extensions" => { "type" => "object" } } },
                 "accessibility" => { "$ref" => "#{common}AccessibilityAttributes" },
                 "checks" => { "type" => "array", "items" => { "$ref" => "#{common}CheckRule" } } }
    catalog = Documented.new(
      { "Restated" => { "properties" => restated },
        "NoId" => { "properties" => restated.except("id") },
        "OtherShape" => { "properties" => restated.merge("catalogId" => { "type" => "integer" },
                                                         "metadata" => { "type" => "string" }) },
        "Branched" => { "allOf" => [{ "oneOf" => [{ "properties" => { "metadata" => { "type" => "string" } } }],
                                      "anyOf" => [{ "properties" => { "checks" => { "type" => "array" } } }] }] },
        "Referring" => { "allOf" => [{ "$ref" => "#/$defs/Paged" }, { "$ref" => "#{common}Checkable" }] },
        "Looping" => { "$ref" => "#/$defs/Loop" } },
      defs: { "Paged" => { "properties" => { "metadata" => { "type" => "object" } } },
              "Loop" => { "allOf" => [{ "$ref" => "#/$defs/Loop" }] } }
    )
    own = ->(type) { A2UI::Dialect::ENVELOPE.select { |member| Envelope.own?(catalog, type, member) } }

    assert_empty own.call("Restated"), "the common envelope written out in place"
    assert_equal %w[catalogId metadata], own.call("NoId"), "a catalogId or metadata without the id beside it"
    assert_equal %w[catalogId metadata], own.call("OtherShape")
    assert_equal %w[metadata checks], own.call("Branched"), "a branch of a combiner declares too"
    assert_equal %w[metadata], own.call("Referring"), "a definition in the catalog is followed, a common type is not"
    assert_empty own.call("Looping")
    assert_empty own.call("Unknown")
    refute Envelope.own?(nil, "Text", "metadata"), "no catalog declares nothing"
    refute Envelope.own?(Object.new, "Text", "metadata"), "nor does a binding without a document"
    refute Envelope.own?(A2UI::Catalogs::Basic.new, "TextField", "checks"), "the basic catalog composes Checkable"
  end

  def test_v0_9_keeps_its_bare_keys_and_its_own_metadata_and_catalog_id
    held = A2UI::Session.new
    rule = { "condition" => { "call" => "required", "args" => { "value" => { "path" => "/email" } } },
             "message" => "Email is required." }
    field = { "id" => "root", "component" => "TextField", "label" => "Email", "value" => { "path" => "/email" },
              "checks" => [rule], "accessibility" => { "label" => "Work email" },
              "metadata" => { "source" => "crm" }, "catalogId" => "urn:none" }
    held.apply_all([{ "version" => "v0.9", "createSurface" => { "surfaceId" => "s", "catalogId" => BASIC_V0_9 } },
                    { "version" => "v0.9", "updateComponents" => { "surfaceId" => "s", "components" => [field] } }])
    surface = held.surface("s")

    assert_empty held.errors
    assert_equal %w[id component label value checks accessibility metadata catalogId], surface.root.keys
    assert_equal({ "root" => ["Email is required."] }, failed(surface))
    assert_same surface.catalog, surface.catalog_of(surface.root), "a v0.9 component names no catalog of its own"
  end

  def test_v0_9_refuses_a_v1_0_envelope_key_its_schema_does_not_declare
    said = lambda do |component, catalogs = A2UI.catalogs, catalog_id = BASIC_V0_9|
      held = A2UI::Session.new(catalogs: catalogs)
      update = { "surfaceId" => "s", "components" => [component] }
      held.apply_all([{ "version" => "v0.9", "createSurface" => { "surfaceId" => "s", "catalogId" => catalog_id } },
                      { "version" => "v0.9", "updateComponents" => update }])
      held.errors.map { |error| error["error"].values_at("code", "message") }
    end
    text = { "id" => "root", "component" => "Text", "text" => "Hi" }

    assert_equal [["VALIDATION_FAILED", "root: '@checks' is a v1.0 component key; v0.9 writes 'checks'"]],
                 said.call(text.merge("@checks" => []))
    assert_equal [["VALIDATION_FAILED", "root: '@metadata' is a v1.0 component key; v0.9 components have no metadata"]],
                 said.call(text.merge("@metadata" => { "extensions" => {} }))
    declaring = Documented.new({ "Text" => { "properties" => { "@metadata" => { "type" => "object" } } } },
                               dialect: V09)

    assert_empty said.call(text.merge("@metadata" => {}), { "odd" => declaring }, "odd")
  end
end
