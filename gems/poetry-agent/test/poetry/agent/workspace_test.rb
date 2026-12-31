# frozen_string_literal: true

require "test_helper"
require "rendering_helper"

module Poetry
  module Agent
    class WorkspaceTest < Minitest::Test
      Stored = Struct.new(:payload, :title)
      TEXT = [{ "id" => "root", "component" => "Text", "text" => "Hello" }].freeze
      FILTER = [
        { "id" => "root", "component" => "Column", "children" => %w[city go] },
        { "id" => "city", "component" => "TextField", "label" => "City", "value" => { "@path" => "/city" },
          "@checks" => [{ "condition" => { "@call" => "required", "args" => { "value" => { "@path" => "/city" } } },
                          "message" => "Name a city" }] },
        { "id" => "go", "component" => "Button", "child" => "go_text",
          "action" => { "event" => { "name" => "look_up",
                                     "context" => { "city" => { "@path" => "/city" } } } } },
        { "id" => "go_text", "component" => "Text", "text" => "**Find** customers" }
      ].freeze

      def workspace(events = [], **)
        Workspace.new(events, **)
      end

      # What an app does with an accepted change: stores it, and rebuilds from the store.
      def stored(change)
        change.messages.map { |message| Stored.new(JSON.parse(JSON.generate(message)), change.title) }
      end

      def test_a_surface_goes_up_and_comes_back_from_what_was_stored
        held = workspace
        change = held.render(surface_id: " Note-1 ", title: "Terms &amp; notes", components: TEXT, data: { rows: [] })

        assert_predicate change, :ok?
        assert_equal({ "ok" => true, "surfaces" => ["note-1"] }, change.to_h)
        assert_equal [["note-1"], [], []], [change.added, change.changed, change.removed]
        assert_equal([%w[version createSurface]], change.messages.map(&:keys))
        assert change.messages.first.dig("createSurface", "sendDataModel")

        [held, workspace(stored(change))].each do |current|
          tile = current.tiles.first

          assert_equal ["note-1", "tile-note-1", "Terms & notes"], [tile.id, tile.dom_id, tile.heading]
          assert_equal({ "rows" => [] }, tile.surface.data)
        end
      end

      def test_a_tile_without_a_title_is_named_by_its_id
        held = workspace
        held.render(surface_id: "late-orders", title: nil, components: TEXT)

        assert_equal "Late orders", held.tile("late-orders").heading
        assert_nil held.tile("other")
      end

      def test_what_is_refused_changes_nothing_and_says_why
        held = workspace
        held.render(surface_id: "note", title: "Note", components: TEXT)
        before = held.entries.dup
        text = ->(props) { [{ "id" => "root", "component" => "Text", "text" => "x" }.merge(props)] }
        {
          { surface_id: "not valid!", components: TEXT } => /surface_id is up to 64/,
          { surface_id: "x", components: [] } => /must have the id "root"/,
          { surface_id: "x", components: "none" } => /must have the id "root"/,
          { surface_id: "x", components: text.call("id" => "a") } => /must have the id "root"/,
          { surface_id: "x",
            components: text.call("component" => "Hologram") } => /unknown component "Hologram"; use one of/,
          { surface_id: "x",
            components: [{ "id" => "root", "component" => "Text" }] } => /Text "root": text is required/,
          { surface_id: "x",
            components: [{ "id" => "root", "component" => "Card", "child" => "root" }] } => /circular/i,
          { surface_id: "x", components: [{ "id" => "root", "component" => "Card", "child" => "gone" }] } =>
            /unknown component id "gone"/
        }.each do |arguments, reason|
          change = held.render(title: "X", **arguments)

          refute_predicate change, :ok?, reason.source
          assert_match reason, change.errors.join("\n")
          assert_equal({ "ok" => false, "errors" => change.errors }, change.to_h)
          assert_empty change.messages
        end
        assert_equal before, held.entries
        assert_equal ["note"], held.tiles.map(&:id)
      end

      def test_a_part_that_is_not_drawn_as_asked_is_a_warning
        change = workspace.render(surface_id: "c", title: "C", components: [
                                    { "id" => "root", "component" => "Column", "children" => %w[a b] },
                                    { "id" => "a", "component" => "Text", "text" => "Here" },
                                    { "id" => "b", "component" => "Metadata", "items" => [] }
                                  ])

        assert_predicate change, :ok?
        assert_equal ['Metadata "b": items must list { label, value }'], change.to_h["warnings"]
      end

      def test_rendering_an_id_again_replaces_it
        held = workspace
        held.render(surface_id: "note", title: "Note", components: TEXT, data: { "old" => 1 })
        change = held.render(surface_id: "NOTE", title: "Again", components: TEXT)

        assert_equal(%w[deleteSurface createSurface], change.messages.map { |message| message.keys.last })
        assert_equal [[], ["note"], []], [change.added, change.changed, change.removed]
        assert_equal({}, held.tile("note").surface.data)
        assert_equal "Again", held.tile("note").heading
      end

      def test_an_update_changes_what_it_names_and_leaves_the_rest
        held = workspace
        held.render(surface_id: "find", title: "Find", components: FILTER, data: { "city" => "Reno", "keep" => 1 })
        change = held.update(surface_id: "find",
                             components: [{ "id" => "go_text", "component" => "Text", "text" => "Go" }],
                             data: { "city" => "York", "a/b" => 2 })

        assert_predicate change, :ok?, change.errors.inspect
        surface = held.tile("find").surface

        assert_equal({ "city" => "York", "keep" => 1, "a/b" => 2 }, surface.data)
        assert_equal "Go", surface.component("go_text")["text"]
        assert_equal "City", surface.component("city")["label"]
        assert_equal "Find", held.tile("find").heading
        assert_equal "Find", workspace(held.entries).tile("find").heading
      end

      def test_an_update_can_be_a_title_alone_and_must_be_something
        held = workspace
        held.render(surface_id: "note", title: "Note", components: TEXT)

        assert_predicate held.update(surface_id: "note", title: "Renamed"), :ok?
        assert_equal "Renamed", held.tile("note").heading
        assert_match(/nothing to change/, held.update(surface_id: "note").errors.first)
        assert_equal ['no surface "gone"; there is note'], held.update(surface_id: "gone", title: "X").errors
        assert_match(/text is required/, held.update(surface_id: "note",
                                                     components: [{ "id" => "a", "component" => "Text" }])
                                             .errors.first)
      end

      def test_removing_a_surface
        held = workspace

        assert_equal ['no surface "note"; the workspace is empty'], held.remove("note").errors
        held.render(surface_id: "note", title: "Note", components: TEXT)
        change = held.remove("Note")

        assert_equal ["note"], change.removed
        assert_empty held.tiles
        assert_empty workspace(held.entries).tiles
      end

      def test_data_can_point_at_what_a_tool_returned
        results = { "orders" => { rows: [{ "n" => 1 }], "totals" => { "by_month" => [{ "m" => "Jan" }] } } }
        held = workspace(results: ->(tool) { results[tool] })
        data = { "rows" => { "fromTool" => "orders", "key" => "rows" },
                 "months" => { fromTool: "orders", key: "totals.by_month" }, "own" => { "a" => 1 } }
        change = held.render(surface_id: "o", title: "O", components: TEXT, data: data)

        assert_predicate change, :ok?, change.errors.inspect
        assert_equal({ "rows" => [{ "n" => 1 }], "months" => [{ "m" => "Jan" }], "own" => { "a" => 1 } },
                     held.tile("o").surface.data)
      end

      def test_data_that_points_at_nothing_is_refused_not_drawn_as_empty
        held = workspace(results: ->(tool) { { "rows" => [] } if tool == "orders" })
        point = lambda do |tool, key|
          held.render(surface_id: "o", title: "O", components: TEXT,
                      data: { "rows" => { "fromTool" => tool, "key" => key } })
        end

        assert_equal ['data: no result of orders has the key "lines"'], point.call("orders", "lines").errors
        assert_equal ['data: no result of refunds has the key "rows"'], point.call("refunds", "rows").errors
        assert_equal ["data: no result of refunds has anything to copy"], point.call("refunds", nil).errors
        assert_predicate point.call("orders", "rows"), :ok?, "a tool that found no rows has an answer"
        assert_match(/no result/, workspace.render(surface_id: "o", title: "O", components: TEXT,
                                                   data: { "r" => { "fromTool" => "orders" } }).errors.first)
      end

      def test_a_press_writes_the_form_and_becomes_a_turn
        held = workspace
        held.render(surface_id: "find", title: "Find a customer", components: FILTER,
                    data: { "city" => "", "secret" => 1 })
        press = held.press(surface_id: "find", source: "go", values: { "/city" => "York", "/secret" => "2" })

        assert_predicate press, :ok?
        assert_equal 'Pressed "Find customers" in Find a customer (look_up {"city":"York"})', press.text
        assert_equal({ "name" => "look_up", "context" => { "city" => "York" } }, press.event)
        assert_equal(["/city"], press.messages.map { |message| message.dig("updateDataModel", "path") })
        assert_equal "Find a customer", held.tile("find").heading
        assert_equal({ "city" => "York", "secret" => 1 }, held.tile("find").surface.data)
        assert_equal({ "city" => "York", "secret" => 1 }, workspace(held.entries).tile("find").surface.data)
      end

      def test_a_press_that_fails_a_check_stores_nothing
        held = workspace
        held.render(surface_id: "find", title: "Find", components: FILTER, data: { "city" => "Reno" })
        before = held.entries.dup
        press = held.press(surface_id: "find", source: "go", values: { "/city" => "" })

        refute_predicate press, :ok?
        assert_equal "Name a city", press.errors["city"].first[:message]
        assert_equal "", press.surface.data["city"], "the page keeps what the person typed"
        assert_empty press.messages
        assert_equal before, held.entries
        assert_equal "Reno", held.tile("find").surface.data["city"]
      end

      def test_each_surface_keeps_its_own_title
        held = workspace
        held.render(surface_id: "a", title: "First", components: TEXT)
        held.render(surface_id: "b", title: "Second", components: TEXT)
        held.update(surface_id: "a", data: { "n" => 1 })

        assert_equal %w[First Second], held.tiles.map(&:heading)

        change = held.update(surface_id: "a", title: "", data: { "n" => 2 })

        assert_equal({ "ok" => true, "surfaces" => ["a"] }, change.to_h)
        assert_nil change.title
        assert_equal %w[First Second], held.tiles.map(&:heading)
        removed = held.remove("a")

        assert_equal({ "ok" => true, "surfaces" => ["a"] }, removed.to_h)
        assert_nil removed.title
      end

      def test_a_new_title_comes_with_the_components_and_data_given
        held = workspace
        held.render(surface_id: "a", title: "First", components: TEXT)
        change = held.update(surface_id: "a", title: "Renamed", data: { "n" => 1 })

        assert_equal(["updateDataModel"], change.messages.map { |message| (message.keys - ["version"]).first })
        assert_equal ["Renamed"], held.tiles.map(&:heading)
      end

      def test_one_component_alone_or_with_symbol_keys_is_read_as_a_list
        held = workspace

        assert_predicate held.render(surface_id: "a", title: "A", components: TEXT.first), :ok?
        symbols = [TEXT.first.transform_keys(&:to_sym), "?"]

        assert_predicate held.render(surface_id: "b", title: "B", components: symbols), :ok?
        assert_equal "Hello", held.tile("b").surface.root["text"]
      end

      def test_a_stored_message_that_no_longer_applies_is_not_blamed_on_the_next_change
        held = workspace([Stored.new({ "version" => "1.0", "updateDataModel" => { "surfaceId" => "gone", "path" => "/a",
                                                                                  "value" => 1 } }, nil)])

        refute_empty held.session.errors
        assert_predicate held.render(surface_id: "a", title: "A", components: TEXT), :ok?
      end

      def test_a_button_repeated_over_rows_is_named_by_its_own_words
        held = workspace
        held.render(surface_id: "a", title: "Orders", data: { "rows" => [{ "n" => 7 }, { "n" => 8 }] }, components: [
                      { "id" => "root", "component" => "List",
                        "children" => { "componentId" => "go", "path" => "/rows" } },
                      { "id" => "go", "component" => "Button", "child" => "words",
                        "action" => { "event" => { "name" => "show", "context" => { "n" => { "@path" => "n" } } } } },
                      { "id" => "words", "component" => "Text", "text" => "Open it" }
                    ])

        assert_equal 'Pressed "Open it" in Orders (show {"n":8})',
                     held.press(surface_id: "a", source: "go@/rows/1").text
      end

      def test_a_button_that_only_acts_on_the_page_sends_the_model_nothing
        held = workspace
        held.render(surface_id: "a", title: "Docs", components: [
                      { "id" => "root", "component" => "Button", "child" => "words", "action" => {
                        "functionCall" => { "@call" => "openUrl", "args" => { "url" => "https://example.com" } }
                      } },
                      { "id" => "words", "component" => "Text", "text" => "Read" }
                    ])

        assert_nil held.press(surface_id: "a", source: "root")
      end

      def test_a_refusal_is_the_problem_in_words
        change = workspace.render(surface_id: "a", title: "A",
                                  components: [{ "id" => "root", "component" => "Card", "child" => "root" }])

        assert_equal ["Circular reference detected: Component 'root' references itself (Self-reference detected)"],
                     change.errors
      end

      def test_a_button_without_words_or_context_is_named_by_its_event
        held = workspace
        held.render(surface_id: "a", title: "Orders", components: [
                      { "id" => "root", "component" => "Button", "child" => "icon",
                        "action" => { "event" => { "name" => "show_late" } } },
                      { "id" => "icon", "component" => "Icon", "name" => "clock" }
                    ])

        assert_equal 'Pressed "Show late" in Orders (show_late)', held.press(surface_id: "a", source: "root").text
      end

      def test_a_press_on_what_is_not_there_is_nothing
        held = workspace
        held.render(surface_id: "find", title: "Find", components: FILTER, data: { "city" => "Reno" })

        assert_nil held.press(surface_id: "gone", source: "go")
        assert_nil held.press(surface_id: "find", source: "gone")
        assert_nil held.press(surface_id: "find", source: "city")
      end

      def test_the_trial_render_uses_the_renderer_it_is_given
        seen = []
        renderer = Object.new
        view = view_context
        renderer.define_singleton_method(:render) { |object| (seen << object.format) && object.render_in(view) }

        workspace(renderer: renderer).render(surface_id: "note", title: "Note", components: TEXT)

        assert_equal [:html], seen
      end

      def test_the_schemas_and_the_instructions_follow_the_catalog
        names = A2UI::Catalogs::Workspace.new.component_names
        render = Workspace.render_schema
        update = Workspace.update_schema

        [render, update].each do |schema|
          assert_equal names, schema.dig("properties", "components", "items", "properties", "component", "enum")
          assert_equal %w[components data surface_id title], schema["properties"].keys.sort
        end
        assert_equal %w[surface_id title components], render["required"]
        assert_equal %w[surface_id], update["required"]
        [render, update].each do |schema|
          refute schema["additionalProperties"]
          assert schema.dig("properties", "components", "items", "additionalProperties"), "each component has its own"
          assert schema.dig("properties", "data", "additionalProperties")
          assert_match(/fromTool/, schema.dig("properties", "data", "description"))
        end
        assert_equal Workspace.instructions, workspace.instructions
        names.each { |name| assert_includes Workspace.instructions, "- #{name}: " }
        %w[render_surface update_surface remove_surface fromTool].each do |word|
          assert_includes Workspace.instructions, word
        end
      end
    end
  end
end
