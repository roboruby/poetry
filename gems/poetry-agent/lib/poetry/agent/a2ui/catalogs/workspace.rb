# frozen_string_literal: true

require "active_support/number_helper"
require_relative "basic"

module Poetry
  module Agent
    module A2UI
      module Catalogs
        # The catalog a {Poetry::Agent::Workspace} composes with: the parts
        # of the basic catalog an app's screens use (text, layout, form
        # controls, buttons) and seven for data - Grid, Stat, Badge, Table,
        # Chart, Metadata and Empty - each rendered with Poetry.
        #
        # What a model may use is declared once, in {.component}: the prompt
        # text it reads ({#prompt}), the names its tools accept
        # ({#component_names}), what a component must carry ({#problems}) and
        # the catalog document ({#document}) all read that declaration. A
        # component the vocabulary does not name is refused, the basic
        # catalog's others among them: an Image would have the reader's
        # browser fetch any address a model writes.
        #
        # Chart is in the vocabulary when poetry-charts is in the bundle.
        #
        # @example An app's own component
        #   class OrdersCatalog < Poetry::Agent::A2UI::Catalogs::Workspace
        #     component "OrderCard", about: "One order.", props: { "number!" => "the order's number" }
        #
        #     private
        #
        #     def render_order_card(component, scope, renderer)
        #       order = Order.find_by(number: renderer.text(component["number"], scope))
        #       order ? renderer.view.render(order) : renderer.warn("no such order")
        #     end
        #   end
        class Workspace < Basic
          # The catalog id a workspace's surfaces name.
          ID = "https://poetryui.com/a2ui/workspace/v1_0/catalog.json"
          # Grid classes by column count. They answer to the surface's own
          # width (a container query), not the window's.
          GRID_COLUMNS = {
            "1" => "grid grid-cols-1 gap-4",
            "2" => "grid grid-cols-1 gap-4 @md:grid-cols-2",
            "3" => "grid grid-cols-1 gap-4 @md:grid-cols-2 @2xl:grid-cols-3",
            "4" => "grid grid-cols-2 gap-4 @2xl:grid-cols-4"
          }.freeze
          # The series colors, in order.
          CHART_COLORS = %w[var(--chart-1) var(--chart-2) var(--chart-3) var(--chart-4) var(--chart-5)].freeze
          # The kinds a Chart may be.
          CHART_KINDS = %w[bar line area pie donut].freeze
          # The width of a chart's own coordinates.
          PLOT_WIDTH = 640
          # A chart's height when it names none, in the same coordinates.
          PLOT_HEIGHT = 280
          # How wide a character of an axis label is reckoned, in the same coordinates.
          LABEL_CHAR_WIDTH = 6.4
          # The Badge variants a model may name.
          BADGE_VARIANTS = %w[default secondary destructive outline success warning info].freeze
          # The most rows a Table draws; its caption says when there are more.
          TABLE_ROW_LIMIT = 50
          # The most rows a Chart draws; the model is told when there are more.
          CHART_ROW_LIMIT = 60
          # The patterns of the two date formats.
          DATE_FORMATS = { "date" => "%b %-d, %Y", "datetime" => "%b %-d, %Y %H:%M" }.freeze

          class << self
            # Declares a component the model may use. A subclass adds its own,
            # rendered by its `render_<name>` method.
            # @param name [String] the component's name, in CamelCase
            # @param about [String] what it is for, as the model reads it
            # @param props [Hash{String => String}] what each property takes; a name ending in `!` is required
            # @param children [Array<String>] the properties that hold child ids
            # @return [void]
            def component(name, about:, props: {}, children: [])
              required = props.keys.select { |prop| prop.end_with?("!") }.map { |prop| prop.delete_suffix("!") }
              own_vocabulary[name] = { about: about, required: required, children: children,
                                       props: props.transform_keys { |prop| prop.delete_suffix("!") } }.freeze
              nil
            end

            # Every declared component, a parent's first.
            # @return [Hash{String => Hash}]
            def vocabulary
              superclass.respond_to?(:vocabulary) ? superclass.vocabulary.merge(own_vocabulary) : own_vocabulary.dup
            end

            private

            # The components this class declares itself.
            def own_vocabulary
              @own_vocabulary ||= {}
            end
          end

          flex = { "children!" => "[component ids]",
                   "justify" => "start|center|end|spaceBetween|spaceAround|spaceEvenly",
                   "align" => "start|center|end|stretch" }
          binding = "{ \"@path\": \"/field\" } binding"

          component "Text", about: "Markdown text: headings, paragraphs, lists, bold, links.",
                            props: { "text!" => "markdown string, or a binding",
                                     "variant" => "\"caption\" for small muted text" }
          component "Grid", about: "Responsive grid; the first choice for laying out Stats and Cards.",
                            props: { "children!" => "[component ids]", "columns" => "1, 2, 3 or 4 (default 2)" },
                            children: ["children"]
          component "Row", about: "Horizontal row.", props: flex
          component "Column", about: "Vertical stack.", props: flex
          component "Card", about: "Bordered panel around one child (usually a Column).",
                            props: { "child!" => "component id" }
          component "Tabs", about: "Tabbed panels.", props: { "tabs!" => "[{ title: string, child: id }]" }
          component "Divider", about: "A separator line.", props: { "axis" => "horizontal|vertical" }
          component "List", about: "Repeats children; with a template it renders one child per item of a bound array.",
                            props: { "children!" => "[ids], or a template { componentId: id, path: \"/items\" } " \
                                                    "whose component uses relative bindings such as " \
                                                    "{ \"@path\": \"name\" }",
                                     "direction" => "vertical|horizontal" }
          component "Stat", about: "One figure: a label over a big value, with an optional change.",
                            props: { "label!" => "string",
                                     "value!" => "formatted string such as \"$7.49B\" or \"50,000\"",
                                     "delta" => "string such as \"+3.2%\"", "trend" => "up|down|flat",
                                     "sentiment" => "positive|negative|neutral, when it differs from the trend",
                                     "description" => "string under the value" }
          component "Badge", about: "A small status word.",
                             props: { "text!" => "string", "variant" => BADGE_VARIANTS.join("|") }
          component "Table", about: "Rows of records.",
                             props: { "columns!" => "[{ key, label, format: text|number|integer|currency|percent|" \
                                                    "date|datetime|badge, align: end, " \
                                                    "variants: { cell value: badge variant } }]",
                                      "rows!" => "{ \"@path\": \"/rows\" } binding to an array of objects",
                                      "caption" => "string",
                                      "maxHeight" => "true for a scrolling table under a fixed header" }
          component "Chart", about: "A chart of rows from the data model.",
                             props: { "kind!" => CHART_KINDS.join("|"),
                                      "data!" => "{ \"@path\": \"/rows\" } binding to an array of objects",
                                      "x" => "row key along the axis (bar, line and area need it)",
                                      "series" => "[{ key, label }] numeric row keys (bar, line and area need it)",
                                      "nameKey" => "row key naming a slice (pie and donut need it)",
                                      "valueKey" => "numeric row key (pie and donut need it)",
                                      "stacked" => "true to stack bars", "horizontal" => "true for bars lying down",
                                      "height" => "160 to 600 (default 280)", "label" => "the chart's accessible name",
                                      "centerLabel" => "title in a donut's hole",
                                      "centerSubtitle" => "line under that title" }
          component "Metadata", about: "Label and value facts about one record.",
                                props: { "items!" => "[{ label, value, format }], or a binding to one",
                                         "columns" => "one|two|three", "orientation" => "vertical|horizontal" }
          component "Empty", about: "What to show when a query returns nothing.",
                             props: { "title!" => "string", "description" => "string",
                                      "icon" => "lucide icon name such as search-x" }
          component "Button", about: "Sends you the event name and its context as a new turn when pressed. Its " \
                                     "child is a Text, the label.",
                              props: { "child!" => "id of a Text", "variant" => "primary|default|borderless",
                                       "action!" => "{ event: { name: \"snake_case_event\", context: { key: literal " \
                                                    "or { \"@path\": \"/field\" } } } }" }
          component "TextField", about: "Text input bound to the data model.",
                                 props: { "label!" => "string", "value!" => binding, "placeholder" => "string",
                                          "variant" => "shortText|longText|number|obscured",
                                          "@checks" => "[{ condition: { \"@call\": required|email|numeric|regex|" \
                                                       "length, args: { value: { \"@path\": \"/field\" }, and " \
                                                       "pattern, min or max where the function takes them } }, " \
                                                       "message }]" }
          component "CheckBox", about: "On or off, bound to the data model.",
                                props: { "label!" => "string", "value!" => "#{binding} to a boolean" }
          component "ChoicePicker", about: "Pick one or several options.",
                                    props: { "label!" => "string", "options!" => "[{ label, value }]",
                                             "value!" => "#{binding} to an array of the chosen values",
                                             "variant" => "\"multipleSelection\" for several",
                                             "displayStyle" => "\"chips\" for a wrapping row",
                                             "filterable" => "true for a searchable dropdown" }
          component "Slider", about: "A number in a range.",
                              props: { "label!" => "string", "value!" => "#{binding} to a number", "min" => "number",
                                       "max" => "number", "steps" => "integer" }
          component "DateTimeInput", about: "A date, a time, or both.",
                                     props: { "label!" => "string", "value!" => "#{binding} to an ISO date string",
                                              "enableDate" => "true", "enableTime" => "true", "min" => "ISO date",
                                              "max" => "ISO date" }
          component "Icon", about: "A lucide icon.", props: { "name!" => "lucide icon name" }

          # A workspace catalog, in A2UI v1.0.
          def initialize
            super(dialect: Dialect::V1_0)
          end

          # The catalog's id.
          # @return [String]
          def id
            self.class::ID
          end

          # The components a model may use here, by name.
          # @return [Hash{String => Hash}]
          def vocabulary
            @vocabulary ||= charts? ? self.class.vocabulary : self.class.vocabulary.except("Chart")
          end

          # The names a model may use here.
          # @return [Array<String>]
          def component_names
            vocabulary.keys
          end

          # The vocabulary as the model reads it.
          # @return [String]
          def prompt
            vocabulary.map do |name, spec|
              props = spec[:props].map do |prop, text|
                "    #{prop}: #{text}#{" (required)" if spec[:required].include?(prop)}"
              end
              ["- #{name}: #{spec[:about]}", *props].join("\n")
            end.join("\n")
          end

          # What is wrong with a component before it is rendered: a name the
          # vocabulary does not hold, or a required property left out.
          # @param component [Hash]
          # @return [Array<String>]
          def problems(component)
            name = component["component"]
            spec = vocabulary[name]
            return ["unknown component #{name.inspect}; use one of #{component_names.join(", ")}"] unless spec

            spec[:required].select { |prop| component[prop].nil? }
                           .map { |prop| "#{name} #{component["id"].inspect}: #{prop} is required" }
          end

          # The catalog document: the basic catalog's entries for the parts
          # taken from it, and an entry for each of the others.
          # @return [Hash]
          def document
            @document ||= begin
              basic = super
              entries = vocabulary.to_h { |name, spec| [name, basic["components"][name] || entry(name, spec)] }
              basic.merge("$id" => id, "catalogId" => id, "components" => entries,
                          "$defs" => basic["$defs"].except("anyComponent"))
            end
          end

          # The child references with the field each sits in.
          # @param component [Hash]
          # @return [Array<Array(String, Object)>]
          def reference_fields(component)
            own = Array(vocabulary.dig(component["component"], :children))
            own.empty? ? super : own.filter_map { |field| [field, component[field]] unless component[field].nil? }
          end

          # Renders a component of the vocabulary; any other warns.
          # @param component [Hash]
          # @param scope [String, nil]
          # @param renderer [Renderer]
          # @return [String] HTML
          def render(component, scope, renderer)
            return super if vocabulary.key?(component["component"])

            renderer.warn("unknown component #{component["component"].inspect}")
          end

          private

          # Whether the app's views have poetry-charts' helpers. This gem
          # does not depend on that one, so its charts are drawn through the
          # helpers and never named as classes.
          def charts?
            defined?(::ActionView::Base) ? ::ActionView::Base.method_defined?(:poetry_bar_chart) : false
          end

          # The document's entry for a component the basic catalog has none for.
          def entry(name, spec)
            { "type" => "object", "description" => spec[:about], "required" => ["component", *spec[:required]],
              "properties" => { "component" => { "const" => name },
                                **spec[:props].transform_values { |text| { "description" => text } } } }
          end

          # A string of the catalog's own, in the page's language.
          def words(key, default, **)
            I18n.t(key, scope: "poetry.agent.workspace", default: default, **)
          end

          # Renders a Grid component in its column count.
          def render_grid(component, scope, renderer)
            classes = GRID_COLUMNS.fetch(component["columns"].to_s, GRID_COLUMNS["2"])
            renderer.view.tag.div(renderer.render_children(component["children"], scope), class: classes)
          end

          # Renders a Stat component with its change and description.
          def render_stat(component, scope, renderer)
            attributes = { label: renderer.text(component["label"], scope),
                           delta: renderer.text(component["delta"], scope).presence,
                           trend: one_of(component["trend"], %w[up down flat]),
                           sentiment: one_of(component["sentiment"], %w[positive negative neutral]) }.compact
            description = renderer.text(component["description"], scope)
            value = renderer.text(component["value"], scope)
            renderer.component(Poetry::Ui::Stat::Component, attributes) do |stat|
              stat.with_description { description } if description.present?
              value
            end
          end

          # Renders a Badge component; an empty text renders nothing.
          def render_badge(component, scope, renderer)
            text = renderer.text(component["text"], scope)
            return renderer.blank if text.empty?

            badge(text, component["variant"], renderer)
          end

          # A badge in a variant a model named, secondary when it is not one.
          def badge(text, variant, renderer, suffix: nil)
            variant = one_of(variant, BADGE_VARIANTS) || :secondary
            renderer.component(Poetry::Ui::Badge::Component, { variant: variant }, suffix: suffix) { text }
          end

          # A value as a symbol when it is one of the allowed, else nil.
          def one_of(value, allowed)
            value.to_sym if allowed.include?(value)
          end

          # Renders a Table component: a header from its columns and up to
          # {TABLE_ROW_LIMIT} rows, whose caption says when there are more.
          def render_table(component, scope, renderer)
            columns = Array(component["columns"]).grep(Hash).select { |column| column["key"].present? }
            return hole(component, renderer, "columns must list { key, label }") if columns.empty?

            rows = Array(renderer.resolve(component["rows"], scope)).grep(Hash)
            caption = table_caption(renderer.text(component["caption"], scope), rows.size)
            attributes = {}
            if component["maxHeight"].present?
              attributes = { sticky_header: true, container_class: "max-h-96",
                             scroll_label: caption || words(:table, "Table") }
            end
            view = renderer.view
            renderer.component(Poetry::Ui::Table::Component, attributes) do
              view.safe_join([caption && view.poetry_table_caption { caption }, table_header(columns, view),
                              table_body(rows.first(TABLE_ROW_LIMIT), columns, renderer)].compact)
            end
          end

          # A table's caption, with how many rows it leaves out.
          def table_caption(caption, count)
            return caption.presence unless count > TABLE_ROW_LIMIT

            words(:first_rows, "%<caption>s (first %<shown>s of %<count>s)",
                  caption: caption.presence || words(:rows, "Rows"), shown: TABLE_ROW_LIMIT, count: count)
          end

          # A table's header row.
          def table_header(columns, view)
            view.poetry_table_header do
              view.poetry_table_row do
                view.safe_join(columns.map do |column|
                  view.poetry_table_head(class: align_class(column)) { heading(column) }
                end)
              end
            end
          end

          # A table's rows, or one line when there are none.
          def table_body(rows, columns, renderer)
            view = renderer.view
            view.poetry_table_body do
              if rows.empty?
                next view.poetry_table_row do
                  view.poetry_table_cell(colspan: columns.size, class: "text-muted-foreground") do
                    words(:no_rows, "No rows")
                  end
                end
              end

              view.safe_join(rows.each_with_index.map do |row, index|
                view.poetry_table_row do
                  view.safe_join(columns.map do |column|
                    view.poetry_table_cell(class: align_class(column)) { table_cell(row, column, index, renderer) }
                  end)
                end
              end)
            end
          end

          # A column's or a series' label, else its key in words.
          def heading(entry)
            entry["label"].presence&.to_s || entry["key"].to_s.humanize
          end

          # Numbers sit at a column's end.
          def align_class(column)
            "text-end" if column["align"] == "end"
          end

          # A cell in its column's format.
          def table_cell(row, column, index, renderer)
            raw = row[column["key"].to_s]
            return formatted(raw, column["format"]) unless column["format"] == "badge"
            return "" if raw.nil?

            variants = column["variants"].is_a?(Hash) ? column["variants"] : {}
            badge(raw.to_s, variants[raw.to_s], renderer, suffix: "#{index}-#{column["key"]}")
          end

          # Renders a Chart component of its kind, telling the model of rows left out.
          def render_chart(component, scope, renderer)
            rows = Array(renderer.resolve(component["data"], scope)).grep(Hash)
            return hole(component, renderer, "data must be a non-empty array of objects") if rows.empty?

            if rows.size > CHART_ROW_LIMIT
              renderer.warn("Chart #{component["id"].inspect}: only the first #{CHART_ROW_LIMIT} of #{rows.size} " \
                            "rows are drawn; give it fewer, larger groups")
              rows = rows.first(CHART_ROW_LIMIT)
            end
            kind = one_of(component["kind"], CHART_KINDS)
            return hole(component, renderer, "kind is one of #{CHART_KINDS.join(", ")}") unless kind

            %i[pie donut].include?(kind) ? pie(component, rows, renderer, kind) : plot(component, rows, renderer, kind)
          end

          # A chart's id and height, for every kind.
          def chart_frame(component, renderer)
            height = component["height"].is_a?(Numeric) ? component["height"].to_i.clamp(160, 600) : PLOT_HEIGHT
            { key: renderer.stable_key, id: renderer.stable_key("chart").parameterize, height: height }
          end

          # Bars, lines or areas over an axis.
          def plot(component, rows, renderer, kind)
            x = component["x"].to_s
            series = Array(component["series"]).grep(Hash).select { |entry| entry["key"].present? }
            return hole(component, renderer, "#{kind} needs x and series [{ key, label }]") if x.empty? || series.empty?

            data = rows.map do |row|
              series.to_h { |entry| [entry["key"].to_sym, number(row[entry["key"]])] }.merge(x.to_sym => row[x].to_s)
            end
            lying = kind == :bar && (component["horizontal"] == true || !labels_fit?(data, x))
            attributes = { data: data, config: series_config(series), **chart_frame(component, renderer) }
            attributes[:orientation] = :horizontal if lying
            attributes[:label] = component["label"].to_s if component["label"].present?
            renderer.view.public_send(:"poetry_#{kind}_chart", **attributes) do |chart|
              chart.with_grid
              lying ? chart.with_y_axis(data_key: x.to_sym) : chart.with_x_axis(data_key: x.to_sym)
              series.each { |entry| chart.public_send(:"with_#{kind}", **mark_options(entry, kind, component)) }
              chart.with_tooltip
              chart.with_legend if series.size > 1
              nil
            end
          end

          # A series' own options on its mark.
          def mark_options(entry, kind, component)
            options = { data_key: entry["key"].to_sym }
            return options unless kind == :bar

            options[:stack] = :stack if component["stacked"] == true
            options.merge(radius: 4)
          end

          # The series' labels and colors.
          def series_config(series)
            series.each_with_index.to_h do |entry, index|
              [entry["key"].to_sym, { label: heading(entry), color: CHART_COLORS[index % CHART_COLORS.size] }]
            end
          end

          # Whether each label fits under its share of the plot; where one does
          # not, the bars lie down and the names get a strip of their own.
          def labels_fit?(data, axis_key)
            data.map { |point| point[axis_key.to_sym].length }.max * LABEL_CHAR_WIDTH <= PLOT_WIDTH.fdiv(data.size)
          end

          # A pie, or a donut with its hole's label.
          def pie(component, rows, renderer, kind)
            name_key, value_key = component.values_at("nameKey", "valueKey").map(&:to_s)
            if name_key.empty? || value_key.empty?
              return hole(component, renderer,
                          "#{kind} needs nameKey and valueKey")
            end

            slices = rows.each_with_index.map do |row, index|
              [:"slice_#{index}", row[name_key].to_s, number(row[value_key])]
            end
            config = { value: { label: component["label"].presence || value_key.humanize } }
            slices.each_with_index do |(key, name, _), index|
              config[key] = { label: name, color: CHART_COLORS[index % CHART_COLORS.size] }
            end
            data = slices.map { |key, _, value| { name: key.to_s, value: value, fill: "var(--color-#{key})" } }
            attributes = { data: data, config: config, width: PLOT_WIDTH, **chart_frame(component, renderer) }
            renderer.view.poetry_pie_chart(**attributes) do |chart|
              chart.with_pie(data_key: :value, name_key: :name, **(kind == :donut ? { inner_radius: 60 } : {}))
              if kind == :donut && component["centerLabel"].present?
                chart.with_center_label(title: renderer.text(component["centerLabel"]),
                                        subtitle: renderer.text(component["centerSubtitle"]).presence)
              end
              chart.with_tooltip
              chart.with_legend
              nil
            end
          end

          # Renders a Metadata component as a list of labelled values.
          def render_metadata(component, scope, renderer)
            items = Array(renderer.resolve(component["items"], scope)).grep(Hash)
            return hole(component, renderer, "items must list { label, value }") if items.empty?

            attributes = { columns: one_of(component["columns"], %w[one two three]),
                           orientation: one_of(component["orientation"], %w[vertical horizontal]) }.compact
            renderer.component(Poetry::Ui::MetadataList::Component, attributes) do |list|
              items.each do |item|
                list.with_item(label: item["label"].to_s) do
                  formatted(item["value"], item["format"])
                end
              end
              nil
            end
          end

          # Renders an Empty component with its icon and description.
          def render_empty(component, scope, renderer)
            title = renderer.text(component["title"], scope)
            description = renderer.text(component["description"], scope)
            icon = icon_name(component["icon"].to_s)
            renderer.component(Poetry::Ui::Empty::Component) do |empty|
              empty.with_media { renderer.component(Poetry::Ui::Icon::Component, name: icon) } if icon.present?
              empty.with_title { title }
              empty.with_description { description } if description.present?
              nil
            end
          end

          # The basic catalog's date input shows no label; here it sits in a Field.
          def render_date_time_input(component, scope, renderer)
            control = super
            field = { id: renderer.control_id(component, scope), label_text: renderer.text(component["label"], scope) }
            renderer.component(Poetry::Ui::Field::Component, field, suffix: "field") { control }
          end

          # A component that cannot be drawn: nothing on the page, the reason to the model.
          def hole(component, renderer, reason)
            renderer.warn("#{component["component"]} #{component["id"].inspect}: #{reason}")
          end

          # A value in one of the vocabulary's formats, in the page's language.
          def formatted(value, format)
            return "" if value.nil?

            numbers = ActiveSupport::NumberHelper
            case format
            when "currency" then numbers.number_to_currency(number(value))
            when "integer" then numbers.number_to_delimited(number(value).to_i)
            when "percent" then numbers.number_to_percentage(number(value), precision: 2)
            when "date", "datetime" then date(value, DATE_FORMATS.fetch(format))
            when "number" then numbers.number_to_delimited(rounded(number(value)))
            else value.is_a?(Numeric) ? numbers.number_to_delimited(rounded(value)) : value.to_s
            end
          end

          # A number, or the number a string such as "$1,234.50" writes.
          def number(value)
            return value if value.is_a?(Numeric)

            text = value.to_s.delete(",$% ")
            text.include?(".") ? text.to_f : text.to_i
          end

          # A decimal at two places, an integer as it is.
          def rounded(number)
            number.is_a?(Float) ? number.round(2) : number
          end

          # A date text in a pattern; one that is no date stays as it came.
          def date(value, pattern)
            time = Time.zone ? Time.zone.parse(value.to_s) : Time.parse(value.to_s)
            time ? I18n.l(time, format: pattern) : value.to_s
          rescue ArgumentError
            value.to_s
          end
        end
      end
    end
  end
end
