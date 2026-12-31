# frozen_string_literal: true

require "test_helper"
require "rendering_helper"

module Poetry
  module Agent
    module A2UI
      class WorkspaceCatalogTest < Minitest::Test
        # An app's own component beside the gem's.
        class OrdersCatalog < Catalogs::Workspace
          component "OrderCard", about: "One order.", props: { "number!" => "its number", "body" => "component id" },
                                 children: ["body"]

          private

          def render_order_card(component, scope, renderer)
            renderer.view.tag.div(renderer.render_children(component["body"], scope),
                                  data: { order: component["number"] })
          end
        end

        def session(catalog = Catalogs::Workspace.new, **)
          Session.new(catalogs: { catalog.id => catalog }, **)
        end

        def draw(components, data: {}, catalog: Catalogs::Workspace.new)
          held = session(catalog)
          held.apply({ "version" => "1.0", "createSurface" => { "surfaceId" => "t", "catalogId" => catalog.id,
                                                                "dataModel" => data, "components" => components } })

          assert_empty held.errors
          renderer = Renderer.new(held.surface("t"), view: view_context, action_url: "/act")
          html = renderer.call
          [Nokogiri::HTML5.fragment(html), renderer.warnings]
        end

        def one(name, props = {}, data: {})
          draw([{ "id" => "root", "component" => name, **props }], data: data)
        end

        def chart(props, rows)
          one("Chart", { "data" => { "@path" => "/rows" }, **props }, data: { "rows" => rows })
        end

        def test_every_component_of_the_vocabulary_has_a_renderer_and_a_line_in_the_prompt
          catalog = Catalogs::Workspace.new

          assert_includes catalog.component_names, "Chart"
          catalog.component_names.each do |name|
            method = "render_#{name.gsub(/([a-z])([A-Z])/, '\1_\2').downcase}"

            assert_includes catalog.private_methods, method.to_sym, name
            assert_match(/^- #{name}: \S/, catalog.prompt)
          end
          assert_match(/^    value: formatted string .* \(required\)$/, catalog.prompt)
          assert_match(/^    delta: string such as "\+3\.2%"$/, catalog.prompt)
        end

        def test_a_component_outside_the_vocabulary_is_refused_the_basic_catalogs_too
          fragment, warnings = one("Image", { "url" => "https://example.com/pixel.png?q=secret" })

          assert_equal ['unknown component "Image"'], warnings
          assert_empty fragment.css("img")
          assert_match(/\Aunknown component "Image"; use one of Text, Grid,/, Catalogs::Workspace.new.problems(
            { "id" => "root", "component" => "Image" }
          ).first)
        end

        def test_problems_name_each_required_property_left_out
          catalog = Catalogs::Workspace.new

          assert_equal ['Stat "a": label is required', 'Stat "a": value is required'],
                       catalog.problems({ "id" => "a", "component" => "Stat" })
          assert_empty catalog.problems({ "id" => "a", "component" => "Stat", "label" => "L", "value" => "0" })
          assert_empty catalog.problems({ "id" => "c", "component" => "CheckBox", "label" => "L", "value" => false })
        end

        def test_an_app_adds_components_of_its_own
          catalog = OrdersCatalog.new
          fragment, warnings = draw([{ "id" => "root", "component" => "OrderCard", "number" => "7", "body" => "t" },
                                     { "id" => "t", "component" => "Text", "text" => "Inside" }], catalog: catalog)

          assert_empty warnings
          assert_equal "Inside", fragment.at_css("[data-order='7']").text.strip
          assert_equal [%w[body t]], catalog.reference_fields({ "component" => "OrderCard", "body" => "t" })
          assert_empty catalog.reference_fields({ "component" => "OrderCard" })
          refute_includes Catalogs::Workspace.new.component_names, "OrderCard"
          assert_includes catalog.component_names, "Stat"
        end

        def test_the_document_holds_the_vocabulary_and_strict_validation_reads_it
          catalog = Catalogs::Workspace.new

          assert_equal catalog.component_names.sort, catalog.document["components"].keys.sort
          assert_equal Catalogs::Workspace::ID, catalog.document["catalogId"]

          basic = Catalogs::Basic.new.document

          assert_equal basic.dig("components", "Text"), catalog.document.dig("components", "Text"),
                       "the basic catalog's own entry stands"

          held = session(catalog, strict: true)
          create = lambda do |id, components|
            held.apply({ "version" => "1.0", "createSurface" => { "surfaceId" => id, "catalogId" => catalog.id,
                                                                  "components" => components } })
          end

          assert_equal ["ok"], create.call("ok", [{ "id" => "root", "component" => "Grid", "children" => ["a"] },
                                                  { "id" => "a", "component" => "Stat", "label" => "L",
                                                    "value" => "1" }])
          create.call("no", [{ "id" => "root", "component" => "Stat", "label" => "L" }])

          assert_equal 1, held.errors.size
          assert_match(/value/, held.errors.first.dig("error", "message"))
        end

        def test_a_grid_lays_its_children_out_in_its_columns
          stat = { "component" => "Stat", "label" => "L", "value" => "1" }
          { 3 => "@2xl:grid-cols-3", "4" => "@2xl:grid-cols-4", 9 => "@md:grid-cols-2" }.each do |columns, expected|
            fragment, warnings = draw([{ "id" => "root", "component" => "Grid", "columns" => columns,
                                         "children" => %w[a b] },
                                       { "id" => "a", **stat }, { "id" => "b", **stat }])

            assert_empty warnings
            assert_includes fragment.at_css(".grid")["class"], expected
            assert_equal 2, fragment.css('[data-slot="stat"]').size
          end
        end

        def test_a_stat_carries_its_change_and_description
          fragment, warnings = one("Stat", { "label" => "Late", "value" => "12", "delta" => "+3", "trend" => "up",
                                             "sentiment" => "negative", "description" => "since Monday" })

          assert_empty warnings
          ["Late", "12", "+3", "since Monday"].each { |text| assert_includes fragment.text, text }

          plain, warnings = one("Stat", { "label" => "L", "value" => "1", "trend" => "sideways" })

          assert_empty warnings
          assert fragment.at_css('[data-slot="stat-description"]')
          assert_nil plain.at_css('[data-slot="stat-description"]')
        end

        def test_a_badge_takes_a_variant_or_none
          { "success" => "success", "loud" => "secondary" }.each do |variant, drawn|
            fragment, = one("Badge", { "text" => "Paid", "variant" => variant })

            assert_equal drawn, fragment.at_css('[data-slot="badge"]')["data-variant"]
          end
          assert_empty one("Badge", { "text" => "" }).first.css('[data-slot="badge"]')
        end

        def test_a_table_formats_its_cells
          columns = [{ "key" => "name", "label" => "Customer" },
                     { "key" => "total", "format" => "currency", "align" => "end" },
                     { "key" => "share", "format" => "percent" }, { "key" => "count", "format" => "integer" },
                     { "key" => "weight", "format" => "number" }, { "key" => "on", "format" => "date" },
                     { "key" => "at", "format" => "datetime" }, { "key" => "plain" },
                     { "key" => "state", "format" => "badge", "variants" => { "Late" => "destructive" } }]
          row = { "name" => "<b>Lumen</b>", "total" => "$1,234.5", "share" => 8.5, "count" => 1200.9,
                  "weight" => 1234.567,
                  "on" => "2026-02-15", "at" => "2026-02-15T09:30:00Z", "plain" => 1000, "state" => "Late" }
          fragment, warnings = one("Table", { "columns" => columns, "rows" => { "@path" => "/rows" },
                                              "caption" => "Orders" },
                                   data: { "rows" => [row, { "on" => "soon" }] })

          assert_empty warnings
          cells = fragment.css("tbody tr").map { |tr| tr.css("td").map { |td| td.text.strip } }

          assert_equal ["<b>Lumen</b>", "$1,234.50", "8.50%", "1,200", "1,234.57", "Feb 15, 2026", "Feb 15, 2026 09:30",
                        "1,000", "Late"], cells.first
          assert_equal ["", "", "", "", "", "soon", "", "", ""], cells.last
          assert_equal(%w[Customer Total], fragment.css("th").first(2).map { |th| th.text.strip })
          assert_includes fragment.css("tbody td")[1]["class"], "text-end"
          assert_equal "destructive", fragment.at_css('tbody [data-slot="badge"]')["data-variant"]
          assert_equal "Orders", fragment.at_css("caption").text.strip
          assert_equal 1, fragment.css('tbody [data-slot="badge"]').size, "no value, no badge"
        end

        def test_a_number_written_as_text_keeps_its_kind
          cell = lambda do |value, format|
            one("Table", { "columns" => [{ "key" => "n", "format" => format }], "rows" => [{ "n" => value }] })
              .first.at_css("td").text.strip
          end

          assert_equal(["1,200", "1,200.5", "0.33"], ["1,200", "1,200.5", 1 / 3.0].map { |n| cell.call(n, "number") })
          assert_equal ["", "Late"], [cell.call("", "date"), cell.call("Late", "badge")]
          columns = [{ "key" => "n", "format" => "badge", "variants" => "x" }]
          plain, = one("Table", { "columns" => columns, "rows" => [{ "n" => "Late" }] })

          assert_equal "secondary", plain.at_css('td [data-slot="badge"]')["data-variant"]
        end

        def test_a_table_says_when_it_has_no_rows_and_when_it_leaves_some_out
          columns = [{ "key" => "n" }, { "key" => "m" }]
          empty, = one("Table", { "columns" => columns, "rows" => { "@path" => "/rows" } }, data: { "rows" => [] })

          assert_equal "No rows", empty.at_css("td[colspan='2']").text.strip
          assert_nil empty.at_css("caption")

          full = ->(count) { Array.new(count) { |n| { "n" => n } } }
          drawn = lambda do |count, props = {}|
            one("Table", { "columns" => columns, "rows" => { "@path" => "/rows" }, **props },
                data: { "rows" => full.call(count) }).first
          end

          assert_nil drawn.call(50).at_css("caption")
          assert_equal "Rows (first 50 of 51)", drawn.call(51).at_css("caption").text.strip
          assert_equal 50, drawn.call(51).css("tbody tr").size
          assert_equal "Orders (first 50 of 60)", drawn.call(60, { "caption" => "Orders" }).at_css("caption").text.strip
          assert drawn.call(2, { "maxHeight" => true }).at_css(".max-h-96"), "a scrolling table keeps a height"
          assert_match(/columns must list/, one("Table", { "columns" => [], "rows" => [] }).last.first)
        end

        def test_every_kind_of_chart_draws_its_rows_through_poetry_charts
          rows = [{ "month" => "Jan", "a" => 10, "b" => "1,002.5" }, { "month" => "Feb", "a" => 12, "b" => nil }]
          %w[bar line area].each do |kind|
            fragment, warnings = chart({ "kind" => kind, "x" => "month", "stacked" => true, "label" => "By month",
                                         "series" => [{ "key" => "a", "label" => "Orders" }, { "key" => "b" }] }, rows)

            assert_empty warnings, kind
            assert_equal 1, fragment.css('[data-slot="chart-svg"]').size, kind
            assert_includes fragment.text, "Orders", "two series have a legend"
          end
          %w[pie donut].each do |kind|
            fragment, warnings = chart(
              { "kind" => kind, "nameKey" => "month", "valueKey" => "a", "centerLabel" => "22" }, rows
            )

            assert_empty warnings, kind
            assert_equal 1, fragment.css('[data-slot="chart-svg"]').size, kind
            assert_includes fragment.text, "Feb"
            assert_equal kind == "donut", fragment.text.include?("22"), kind
          end
        end

        def test_a_chart_has_the_height_the_name_and_the_grid_it_was_given
          rows = [{ "month" => "Jan", "a" => 1, "b" => 2 }]
          line = { "kind" => "line", "x" => "month", "series" => [{ "key" => "a", "label" => "" }] }
          box = ->(props) { chart({ **line, **props }, rows).first.at_css('[data-slot="chart-svg"]')["viewBox"] }

          assert_equal ["0 0 640 280", "0 0 640 200", "0 0 640 160", "0 0 640 600", "0 0 640 280"],
                       [{}, { "height" => 200 }, { "height" => 2 }, { "height" => 9000 },
                        { "height" => "tall" }].map(&box)

          fragment, = chart({ **line, "label" => "By month" }, rows)

          assert_includes fragment.to_html, 'aria-label="By month"'
          assert_includes chart(line, rows).first.to_html, 'aria-label="Line chart: A"'
          assert fragment.at_css('[data-slot="chart-grid"]')
          assert fragment.at_css('[data-slot="chart-tooltip"]')
          assert_nil fragment.at_css('[data-slot="chart-legend-item"]'), "one series needs no legend"

          fragment, = chart({ **line, "series" => [{ "key" => "a", "label" => "" }, { "key" => "b" }, 3] }, rows)

          assert_equal(%w[A B], fragment.css('[data-slot="chart-legend-item"]').map { |item| item.text.strip })
        end

        def test_bars_stack_only_when_asked
          bars = lambda do |props|
            chart({ "kind" => "bar", "x" => "m", "series" => [{ "key" => "a" }, { "key" => "b" }], **props },
                  [{ "m" => "Jan", "a" => 1, "b" => 2 }]).first.at_css('[data-slot="chart-svg"]').to_html
          end

          columns = lambda do |html|
            bars_of = Nokogiri::HTML5.fragment(html).css("path[d], rect[x]")
            bars_of.map { |bar| (bar["d"] || bar["x"])[/[\d.]+/] }.uniq.size
          end

          assert_operator columns.call(bars.call({ "stacked" => true })), :<, columns.call(bars.call({}))
          assert_equal bars.call({}), bars.call({ "stacked" => false })
          refute_equal bars.call({}), bars.call({ "stacked" => true })
        end

        def test_series_and_slices_take_the_five_chart_colors_in_turn
          expected = [1, 2, 3, 4, 5, 1].map { |n| "var(--chart-#{n})" }
          keys = %w[a b c d e f]
          colors = ->(fragment) { fragment.at_css("style").text.split(".dark").first.scan(/var\(--chart-\d\)/) }

          assert_equal expected, colors.call(chart({ "kind" => "line", "x" => "m",
                                                     "series" => keys.map { |key| { "key" => key } } },
                                                   [{ "m" => "Jan" }]).first)
          assert_equal expected, colors.call(chart({ "kind" => "pie", "nameKey" => "m", "valueKey" => "n" },
                                                   keys.map { |key| { "m" => key, "n" => 1 } }).first)
        end

        def test_a_donut_has_a_hole_with_its_label
          rows = [{ "m" => "Jan", "n" => 1 }, { "m" => "Feb", "n" => 2 }]
          pie = ->(props) { chart({ "nameKey" => "m", "valueKey" => "n", **props }, rows).first }
          donut = pie.call({ "kind" => "donut", "centerLabel" => "3", "centerSubtitle" => "orders" })

          assert_match(/3\s*orders/, donut.at_css('[data-slot="chart-svg"]').text)
          assert donut.at_css('[data-slot="chart-legend-item"]')
          assert_includes donut.to_html, "Pie chart: N, Jan, Feb"
          assert_includes pie.call({ "kind" => "pie", "label" => "Orders" }).to_html, "Pie chart: Orders, Jan, Feb"
          refute_equal donut.css("text").size, pie.call({ "kind" => "donut" }).css("text").size
          assert donut.at_css('[data-slot="chart-tooltip"]')
          refute_equal(*%w[pie donut].map { |kind| pie.call({ "kind" => kind }).css("path").map { |path| path["d"] } })
        end

        def test_what_is_cut_off_is_the_end
          count = ->(size) { Array.new(size) { |n| { "n" => n, "m" => "m#{n}." } } }
          table, = one("Table", { "columns" => [{ "key" => "m" }], "rows" => count.call(51) })

          assert_equal %w[m0. m49.], table.css("tbody td").map { |td| td.text.strip }.values_at(0, -1)

          bars, = chart({ "kind" => "bar", "x" => "m", "series" => [{ "key" => "n" }] }, count.call(61))

          assert_includes bars.to_html, "m0."
          refute_includes bars.to_html, "m60."
        end

        def test_a_scrolling_table_is_named_and_a_column_that_is_no_object_is_passed_over
          columns = [3, { "key" => "n", "label" => "" }]
          table = lambda do |props|
            one("Table", { "columns" => columns, "rows" => [{ "n" => true }], **props }).first
          end
          named = table.call({ "maxHeight" => true, "caption" => "Orders" })

          assert_equal(%w[Orders Table], [named, table.call({ "maxHeight" => true })].map do |drawn|
            drawn.at_css('[data-slot="table-container"]')["aria-label"]
          end)
          assert_nil table.call({}).at_css('[data-slot="table-container"]')["aria-label"]
          assert_equal(["N"], named.css("th").map { |th| th.text.strip })
          refute_includes named.at_css("th")["class"], "text-end"
          assert_equal "true", named.at_css("td").text.strip
        end

        def test_an_empty_state_needs_no_description_or_icon
          fragment, warnings = one("Empty", { "title" => "No orders" })

          assert_empty warnings
          assert_nil fragment.at_css('[data-slot="empty-description"]')
          assert_nil fragment.at_css("svg")
          described = one("Empty", { "title" => "No orders", "description" => "Nothing is late" }).first

          assert_equal "Nothing is late", described.at_css('[data-slot="empty-description"]').text.strip
        end

        def test_dates_are_read_in_the_apps_time_zone
          drawn = lambda do
            one("Metadata", { "items" => [{ "label" => "At", "value" => "2026-02-15T23:30:00Z",
                                            "format" => "datetime" }] }).first.text
          end

          Time.use_zone("Tokyo") { assert_includes drawn.call, "Feb 16, 2026 08:30" }
          Time.use_zone("UTC") { assert_includes drawn.call, "Feb 15, 2026 23:30" }
        end

        def test_bars_whose_names_do_not_fit_under_them_lie_down
          axis = lambda do |names, props = {}|
            fragment, = chart({ "kind" => "bar", "x" => "name", "series" => [{ "key" => "n" }], **props },
                              names.map { |name| { "name" => name, "n" => 1 } })
            fragment.css('[data-slot="chart-x-axis"], [data-slot="chart-y-axis"]').map { |node| node["data-slot"] }
          end

          # Ten bars have 64 units each, and ten characters take 64.
          assert_equal ["chart-x-axis"], axis.call(Array.new(10) { |n| "2024-01-#{n + 10}" })
          assert_equal ["chart-y-axis"], axis.call(Array.new(10) { |n| "2024-01-1#{n + 10}" })
          assert_equal ["chart-y-axis"], axis.call(["a", "b" * 60]), "the longest name decides"
          assert_equal ["chart-y-axis"], axis.call(%w[a b], { "horizontal" => true })
        end

        def test_a_chart_that_cannot_be_drawn_or_leaves_rows_out_tells_the_model
          rows = [{ "month" => "Jan", "a" => 1 }]

          assert_equal ['Chart "root": bar needs x and series [{ key, label }]'], chart({ "kind" => "bar" }, rows).last
          [{ "x" => "month" }, { "series" => [{ "key" => "a" }] }].each do |half|
            assert_equal ['Chart "root": bar needs x and series [{ key, label }]'],
                         chart({ "kind" => "bar", **half }, rows).last
          end
          assert_equal ['Chart "root": pie needs nameKey and valueKey'],
                       chart({ "kind" => "pie", "valueKey" => "a" }, rows).last
          assert_equal ['Chart "root": pie needs nameKey and valueKey'],
                       chart({ "kind" => "pie", "nameKey" => "a" }, rows).last
          assert_equal ['Chart "root": kind is one of bar, line, area, pie, donut'],
                       chart({ "kind" => "radar" }, rows).last
          assert_equal ['Chart "root": data must be a non-empty array of objects'], chart({ "kind" => "bar" }, []).last

          line = { "kind" => "line", "x" => "month", "series" => [{ "key" => "a" }] }

          assert_empty chart(line, rows * 60).last
          assert_match(/only the first 60 of 61 rows are drawn/, chart(line, rows * 61).last.first)
        end

        def test_without_poetry_charts_the_vocabulary_has_no_chart
          catalog = Class.new(Catalogs::Workspace) { define_method(:charts?) { false } }.new

          refute_includes catalog.component_names, "Chart"
          refute_match(/^- Chart/, catalog.prompt)
          refute_includes catalog.document["components"], "Chart"
        end

        def test_metadata_empty_and_a_labelled_date
          fragment, warnings = one("Metadata", { "columns" => "two", "items" => [
                                     { "label" => "Opened", "value" => "2026-02-15", "format" => "date" }
                                   ] })

          assert_empty warnings
          assert_includes fragment.text, "Opened"
          assert_includes fragment.text, "Feb 15, 2026"
          assert_match(/items must list/, one("Metadata", { "items" => [] }).last.first)

          fragment, warnings = one("Empty",
                                   { "title" => "No orders", "description" => "Nothing is late", "icon" => "search-x" })

          assert_empty warnings
          assert_includes fragment.text, "No orders"
          assert fragment.at_css("svg")

          fragment, warnings = one("DateTimeInput", { "label" => "From", "value" => { "@path" => "/from" },
                                                      "enableDate" => true },
                                   data: { "from" => "2026-01-01" })

          assert_empty warnings
          input = fragment.at_css('input[type="date"]')

          assert_equal "From", fragment.at_css("label[for='#{input["id"]}']").text.strip
          assert_equal "2026-01-01", input["value"]
        end

        def test_the_class_candidates_hold_the_classes_the_catalogs_write
          candidates = A2UI.class_candidates

          %w[flex-col gap-4 max-h-96 text-muted-foreground @md:grid-cols-2 @2xl:grid-cols-4].each do |name|
            assert_includes candidates, name
          end
          assert(candidates.none? { |word| word.match?(/[^\w@:.-]/) }, "only words a class can be")
          assert_equal candidates.uniq, candidates
          assert_empty candidates & %w[about the flex], "no prose, and nothing the components already list"
        end

        def test_two_renders_are_the_same_bytes_so_a_morph_pairs_them
          components = [{ "id" => "root", "component" => "Column", "children" => %w[c t] },
                        { "id" => "c", "component" => "Chart", "kind" => "bar", "x" => "m",
                          "series" => [{ "key" => "n" }],
                          "data" => [{ "m" => "Jan", "n" => 1 }] },
                        { "id" => "t", "component" => "Table", "columns" => [{ "key" => "s", "format" => "badge" }],
                          "rows" => [{ "s" => "Late" }, { "s" => "Late" }] }]

          assert_equal draw(components).first.to_html, draw(components).first.to_html
          keys = draw(components).first.css("[id]").map { |node| node["id"] }

          assert_equal keys.uniq, keys
        end
      end
    end
  end
end
