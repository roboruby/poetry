# frozen_string_literal: true

require_relative "../pointer"
require_relative "../markdown"

module Poetry
  module Agent
    module A2UI
      # The catalog bindings a {Surface} renders through: how a catalog's
      # components reference their children, which of them are bound
      # inputs, and how each one renders with Poetry.
      module Catalogs
        # The A2UI basic catalog (v1.0) rendered with Poetry: every one of
        # its components maps onto a library component or a plain element,
        # its enums onto the library's axes, its bound inputs onto named
        # form controls, and its check rules onto native constraint
        # attributes where the browser can enforce them.
        class Basic
          # The catalog id agents name in `createSurface`.
          ID = "https://a2ui.org/specification/v1_0/catalogs/basic/catalog.json"
          # The v0.9 basic catalog's id, and the one AG-UI's A2UI toolkits send for it.
          V0_9_IDS = %w[https://a2ui.org/specification/v0_9/catalogs/basic/catalog.json
                        https://a2ui.org/specification/v0_9/basic_catalog.json].freeze
          # Heading levels by the v0.9 Text `variant` values.
          HEADINGS = %w[h1 h2 h3 h4 h5].freeze
          # The class that lays a ChoicePicker's chips out as pills in a
          # wrapping row (its rules ship in the gem's stylesheet).
          CHIPS = "a2ui-chips"

          # Main-axis alignment classes by the catalog's `justify` values.
          JUSTIFY = { "start" => "justify-start", "center" => "justify-center", "end" => "justify-end",
                      "spaceBetween" => "justify-between", "spaceAround" => "justify-around",
                      "spaceEvenly" => "justify-evenly", "stretch" => "justify-stretch" }.freeze
          # Cross-axis alignment classes by the catalog's `align` values.
          ALIGN = { "start" => "items-start", "center" => "items-center", "end" => "items-end",
                    "stretch" => "items-stretch" }.freeze
          # The list element and its marker classes by a v0.9 List's `listStyle` (`none` stays a plain container).
          LIST_STYLES = { "ordered" => [:ol, "list-decimal ps-6"], "unordered" => [:ul, "list-disc ps-6"] }.freeze
          # Object-fit classes by the Image `fit` values.
          FIT = { "contain" => "object-contain", "cover" => "object-cover", "fill" => "object-fill",
                  "none" => "object-none", "scaleDown" => "object-scale-down" }.freeze
          # Sizing classes by the Image `variant` values.
          IMAGE_VARIANTS = { "icon" => "size-6", "avatar" => "size-10 rounded-full",
                             "smallFeature" => "w-full max-w-32", "mediumFeature" => "w-full max-w-sm",
                             "largeFeature" => "w-full max-w-2xl", "header" => "w-full" }.freeze
          # Poetry's Button variant by the catalog's Button `variant` values.
          BUTTON_VARIANTS = { "primary" => :default, "default" => :outline, "borderless" => :ghost }.freeze
          # Lucide names for the Material-style icon names agents tend to
          # emit; anything else converts camelCase to kebab-case as is.
          ICON_ALIASES = { "skip-previous" => "skip-back", "skip-next" => "skip-forward", "play-arrow" => "play",
                           "favorite" => "heart", "favorite-border" => "heart", "close" => "x",
                           "arrow-back" => "arrow-left", "arrow-forward" => "arrow-right",
                           "more-vert" => "ellipsis-vertical", "more-horiz" => "ellipsis", "delete" => "trash-2",
                           "edit" => "pencil", "add" => "plus", "remove" => "minus", "notifications" => "bell",
                           "person" => "user", "email" => "mail", "schedule" => "clock", "event" => "calendar",
                           "location-on" => "map-pin", "visibility" => "eye", "visibility-off" => "eye-off",
                           "home" => "house", "shopping-cart" => "shopping-cart", "account-circle" => "circle-user",
                           "attach-file" => "paperclip", "calendar-today" => "calendar", "call" => "phone",
                           "error" => "circle-alert", "favorite-off" => "heart-off", "help" => "circle-help",
                           "notifications-off" => "bell-off", "payment" => "credit-card", "photo" => "image",
                           "print" => "printer", "refresh" => "refresh-cw", "stop" => "square",
                           "volume-down" => "volume-1", "volume-mute" => "volume-x", "volume-up" => "volume-2",
                           "warning" => "triangle-alert" }.freeze
          # A ChoicePicker's resolved options, binding, selection, and label.
          Choice = Struct.new(:options, :path, :selected, :label, keyword_init: true)
          # The bound kinds of the input components.
          INPUT_KINDS = { "TextField" => :string, "CheckBox" => :boolean, "Slider" => :number,
                          "ChoicePicker" => :string_list, "DateTimeInput" => :string }.freeze

          # The protocol version the catalog is built for.
          # @return [Dialect]
          attr_reader :dialect

          # The basic catalog of a protocol version (both versions' catalogs
          # hold the same components and functions).
          # @param dialect [Dialect]
          def initialize(dialect: Dialect::V1_0)
            @dialect = dialect
          end

          # The basic catalog's document for the binding's version, as the
          # specification publishes it (strict validation reads it).
          # @return [Hash]
          def document
            Schemas.basic_catalog(dialect)
          end

          # The basic catalog's id in its version.
          # @return [String]
          def id
            dialect.v1? ? ID : V0_9_IDS.first
          end

          # The basic catalog's function set.
          # @return [Functions] the basic catalog's function set
          def functions
            Functions.basic
          end

          # The child references of a component (ids, id lists, templates).
          #
          # @param component [Hash]
          # @return [Array<Object>]
          def references(component)
            reference_fields(component).map(&:last)
          end

          # The child references with the field each sits in (`children`,
          # `child`, `tabs[0].child`), for what names a reference in a message.
          #
          # @param component [Hash]
          # @return [Array<Array(String, Object)>]
          def reference_fields(component)
            fields = case component["component"]
                     when "Row", "Column", "List" then [["children", component["children"]]]
                     when "Card", "Button" then [["child", component["child"]]]
                     when "Modal" then [["trigger", component["trigger"]], ["content", component["content"]]]
                     when "Tabs"
                       Array(component["tabs"]).each_with_index.map do |tab, index|
                         ["tabs[#{index}].child", tab.is_a?(Hash) ? tab["child"] : nil]
                       end
                     else []
                     end
            fields.reject { |pair| pair.last.nil? }
          end

          # The bound input of a component, if it is one.
          #
          # @param component [Hash]
          # @param scope [String, nil]
          # @param dialect [Dialect] the surface's protocol version
          # @return [Array<Hash>] `{ path:, kind: }`
          def inputs(component, scope, dialect)
            kind = INPUT_KINDS[component["component"]]
            path = dialect.path(component["value"])
            return [] unless kind && path

            kind = :number if component["component"] == "TextField" && component["variant"] == "number"
            [{ path: Pointer.absolute(path, scope), kind: kind }]
          end

          # Renders a basic catalog component by dispatching on its name; an unknown one warns.
          # @param component [Hash]
          # @param scope [String, nil]
          # @param renderer [Renderer]
          # @return [String] HTML
          def render(component, scope, renderer)
            name = component["component"]
            method = :"render_#{name.gsub(/([a-z])([A-Z])/, '\1_\2').downcase}"
            return renderer.warn("unknown basic catalog component #{name.inspect}") unless respond_to?(method, true)

            send(method, component, scope, renderer)
          end

          private

          # Renders a Text component: a caption as muted small text, a v0.9
          # heading variant as a heading, anything else as typeset markdown.
          def render_text(component, scope, renderer)
            text = renderer.text(component["text"], scope)
            if HEADINGS.include?(component["variant"])
              renderer.component(Poetry::Ui::Typeset::Component) do
                renderer.view.content_tag(component["variant"], Markdown.strip(text))
              end
            elsif component["variant"] == "caption"
              renderer.view.tag.div(renderer.markdown(text), class: "text-sm text-muted-foreground")
            else
              renderer.component(Poetry::Ui::Typeset::Component) { renderer.markdown(text) }
            end
          end

          # Renders an Image component with its fit and size variant; an empty url renders nothing.
          def render_image(component, scope, renderer)
            url = renderer.text(component["url"], scope)
            return renderer.blank if url.empty?

            classes = ["rounded-md", FIT.fetch(component["fit"], "object-fill"),
                       IMAGE_VARIANTS.fetch(component["variant"], IMAGE_VARIANTS["mediumFeature"])]
            renderer.view.tag.img(src: url, alt: renderer.text(component["description"], scope),
                                  class: classes.join(" "), loading: "lazy")
          end

          # Renders an Icon component through Poetry's icon set; an empty name renders nothing.
          def render_icon(component, scope, renderer)
            name = icon_name(renderer.text(component["name"], scope))
            return renderer.blank if name.empty?

            renderer.component(Poetry::Ui::Icon::Component, name: name, class: "size-5")
          end

          # An icon name as kebab-case, through the alias table.
          def icon_name(raw)
            kebab = raw.strip.gsub(/([a-z0-9])([A-Z])/, '\1-\2').tr("_ ", "--").downcase
            ICON_ALIASES.fetch(kebab, kebab)
          end

          # Renders a Video component as a native player with its poster.
          def render_video(component, scope, renderer)
            url = renderer.text(component["url"], scope)
            return renderer.blank if url.empty?

            poster = renderer.text(component["posterUrl"], scope)
            renderer.view.tag.video(controls: true, src: url, poster: poster.empty? ? nil : poster,
                                    class: "w-full rounded-md")
          end

          # Renders an AudioPlayer component as a native player with its label.
          def render_audio_player(component, scope, renderer)
            url = renderer.text(component["url"], scope)
            return renderer.blank if url.empty?

            description = renderer.text(component["description"], scope)
            renderer.view.tag.audio(controls: true, src: url, "aria-label": description.empty? ? nil : description,
                                    class: "w-full")
          end

          # Renders a Row component as a horizontal flex container.
          def render_row(component, scope, renderer)
            flex(component, scope, renderer, "flex-row")
          end

          # Renders a Column component as a vertical flex container.
          def render_column(component, scope, renderer)
            flex(component, scope, renderer, "flex-col")
          end

          # A flex container in a direction, with the justify and align mappings and the weighted children.
          def flex(component, scope, renderer, direction)
            classes = ["flex", direction, "gap-4", JUSTIFY.fetch(component["justify"], "justify-start"),
                       ALIGN.fetch(component["align"], "items-stretch")]
            renderer.view.tag.div(weighted_children(component["children"], scope, renderer),
                                  class: classes.join(" "), aria: renderer.aria(component, scope))
          end

          # A child's `weight` is its flex-grow share of the container.
          def weighted_children(reference, scope, renderer)
            items = renderer.surface.expand(reference, scope).map do |child_id, child_scope|
              html = renderer.render_component(child_id, child_scope)
              weight = renderer.surface.component(child_id)&.fetch("weight", nil)
              weight.is_a?(Numeric) ? renderer.view.tag.div(html, style: "flex: #{weight} 1 0%") : html
            end
            renderer.view.safe_join(items)
          end

          # Renders a List component as a scrolling flex container in its
          # direction. A v0.9 `listStyle` of `ordered` or `unordered` makes
          # it a numbered or a bulleted list, an item per child.
          def render_list(component, scope, renderer)
            horizontal = component["direction"] == "horizontal"
            classes = ["flex gap-2", horizontal ? "flex-row overflow-x-auto" : "flex-col overflow-y-auto",
                       ALIGN.fetch(component["align"], "items-stretch")]
            element, marker = LIST_STYLES[component["listStyle"]]
            unless element
              return renderer.view.tag.div(renderer.render_children(component["children"], scope),
                                           class: classes.join(" "))
            end

            items = renderer.surface.expand(component["children"], scope).map do |child_id, child_scope|
              renderer.view.tag.li(renderer.render_component(child_id, child_scope))
            end
            renderer.view.content_tag(element, renderer.view.safe_join(items), class: [*classes, marker].join(" "))
          end

          # Renders a Card component around its child.
          def render_card(component, scope, renderer)
            renderer.component(Poetry::Ui::Card::Component) { renderer.render_children(component["child"], scope) }
          end

          # Renders a Tabs component, one tab per entry; no tabs renders nothing.
          def render_tabs(component, scope, renderer)
            tabs = Array(component["tabs"]).grep(Hash)
            return renderer.blank if tabs.empty?

            label = renderer.aria_label(component, scope) || "Tabs"
            renderer.component(Poetry::Ui::Tabs::Component, label: label) do |instance|
              tabs.each_with_index do |tab, index|
                instance.with_tab(renderer.text(tab["title"], scope), value: "tab-#{index}") do
                  renderer.render_children(tab["child"], scope)
                end
              end
              nil
            end
          end

          # Renders a Divider component as a separator in its axis.
          def render_divider(component, _scope, renderer)
            orientation = component["axis"] == "vertical" ? :vertical : :horizontal
            renderer.component(Poetry::Ui::Separator::Component, orientation: orientation)
          end

          # The trigger's Button collapses into the dialog's own trigger
          # button (no nested interactives); anything else renders inside it.
          def render_modal(component, scope, renderer)
            trigger = renderer.surface.component(component["trigger"])
            return renderer.warn("Modal #{component["id"].inspect}: unknown trigger") unless trigger

            title = renderer.aria_label(component, scope) || label_of(trigger, scope, renderer) || "Dialog"
            renderer.component(Poetry::Ui::Dialog::Component) do |dialog|
              dialog.with_trigger(variant: BUTTON_VARIANTS.fetch(trigger["variant"], :outline)) do
                if trigger["component"] == "Button"
                  button_content(trigger, scope, renderer)
                else
                  renderer.render_component(component["trigger"], scope)
                end
              end
              dialog.with_title { title }
              renderer.render_children(component["content"], scope)
            end
          end

          # Renders a Button component with its variant, label, action attributes and content.
          def render_button(component, scope, renderer)
            attributes = { variant: BUTTON_VARIANTS.fetch(component["variant"], :outline) }
            aria = renderer.aria(component, scope)
            attributes[:aria] = aria if aria.any?
            attributes.merge!(action_attributes(component, scope, renderer))
            keyed(component, scope, renderer, attributes)
            button = renderer.component(Poetry::Ui::Button::Component, attributes) do
              button_content(component, scope, renderer)
            end
            with_error(component, scope, renderer, button)
          end

          # An agent event submits; `openUrl` links (the function validates
          # the URL); any other local action has no renderer-side meaning.
          def action_attributes(component, scope, renderer)
            action = component["action"]
            return { type: :button } unless action.is_a?(Hash)

            if renderer.surface.event_of(component)
              if renderer.surface.shorthand?(action)
                renderer.warn("#{component["component"]} #{component["id"].inspect}: an action without `event` " \
                              "(the v0.9 docs' shorthand) is read as one")
              end
              return renderer.submit_attributes(component, scope)
            end

            call = action["functionCall"]
            return { type: :button } unless call.is_a?(Hash)

            name = renderer.surface.dialect.call_name(call)
            if name == "openUrl"
              url = renderer.link_target(call, scope)
              return { href: url } if url
            else
              renderer.warn("Button #{component["id"].inspect}: local action #{name.inspect} is not supported")
            end
            { type: :button, disabled: true }
          end

          # A checked control carries an error slot the server fills on a
          # rejected action and the client-side evaluator fills as the user
          # types; an unchecked control without a failure renders bare.
          def with_error(component, scope, renderer, control)
            error = renderer.error_for(component, scope)
            return control unless error || rules(component, renderer.surface.dialect)

            note = renderer.view.tag.p(error, id: "#{renderer.control_id(component, scope)}-error",
                                              class: "text-sm text-destructive", role: "alert",
                                              hidden: error.nil?, data: { a2ui_error_for: renderer.current_key })
            renderer.view.safe_join([control, note])
          end

          # The attributes that let the client-side evaluator find a control
          # and read its error slot.
          def keyed(component, scope, renderer, attributes)
            attributes[:data] = (attributes[:data] || {}).merge(a2ui_key: renderer.current_key)
            warn_flat_rules(component, renderer)
            if rules(component, renderer.surface.dialect)
              described = "#{renderer.control_id(component, scope)}-error"
              attributes[:aria] = (attributes[:aria] || {}).merge(describedby: described)
            end
            attributes
          end

          # The v0.9 docs write a check rule flat (`{ "call", "args", "message" }`);
          # it is read as its condition, with a warning.
          def warn_flat_rules(component, renderer)
            flat = Array(rules(component, renderer.surface.dialect)).grep(Hash).any? do |rule|
              !rule.key?("condition") && Checks.condition(rule, renderer.surface.dialect)
            end
            return unless flat

            renderer.warn("#{component["component"]} #{component["id"].inspect}: a check rule without `condition` " \
                          "(the v0.9 docs' flat form) is read as one")
          end

          # A Text child becomes the button's label (plain, no block markup).
          def button_content(component, scope, renderer)
            label = label_of(component, scope, renderer)
            label || renderer.render_children(component["child"], scope)
          end

          # The plain text of a component's Text child, or nil.
          def label_of(component, scope, renderer)
            child = renderer.surface.component(component["child"])
            return unless child && child["component"] == "Text"

            Markdown.strip(renderer.text(child["text"], scope))
          end

          # Renders a TextField component as a bound input with its placeholder, checks and error.
          def render_text_field(component, scope, renderer)
            path = renderer.surface.binding_path(component["value"])
            attributes = { id: renderer.control_id(component, scope), value: renderer.text(component["value"], scope) }
            attributes[:name] = renderer.input_name(path, scope) if path
            placeholder = renderer.text(component["placeholder"], scope)
            attributes[:placeholder] = placeholder unless placeholder.empty?
            attributes.merge!(check_attributes(component, renderer.surface.dialect))
            native = validation_pattern(component["validationRegexp"])
            attributes[:pattern] ||= native if native
            error = renderer.error_for(component, scope)
            attributes[:invalid] = true if error
            keyed(component, scope, renderer, attributes)
            control = if component["variant"] == "longText"
                        renderer.component(Poetry::Ui::Textarea::Component, attributes.except(:type).merge(rows: 3))
                      else
                        attributes[:type] ||= { "number" => :number, "obscured" => :password }.fetch(
                          component["variant"], :text
                        )
                        renderer.component(Poetry::Ui::Input::Component, attributes)
                      end
            field = { id: attributes[:id], label_text: renderer.text(component["label"], scope) }
            field[:required] = true if attributes[:required]
            field[:invalid] = true if error
            with_error(component, scope, renderer, renderer.component(Poetry::Ui::Field::Component, field) { control })
          end

          # Renders a CheckBox component as a bound checkbox beside its label
          # (a Field's boolean-control row, the label visible and paired by
          # `for`), with its error; one without a label text is bare, named
          # for assistive technology only.
          def render_check_box(component, scope, renderer)
            path = renderer.surface.binding_path(component["value"])
            label = renderer.text(component["label"], scope)
            attributes = { id: renderer.control_id(component, scope), value: "true", unchecked_value: "false",
                           checked: Functions.truthy?(renderer.resolve(component["value"], scope)) }
            attributes[:label] = accessible_label(component, scope, renderer) if label.empty?
            attributes[:name] = renderer.input_name(path, scope) if path
            attributes[:required] = true if check_attributes(component, renderer.surface.dialect)[:required]
            error = renderer.error_for(component, scope)
            keyed(component, scope, renderer, attributes)
            box = renderer.component(Poetry::Ui::Checkbox::Component, attributes)
            return with_error(component, scope, renderer, box) if label.empty?

            field = { id: attributes[:id], label_text: label, orientation: :horizontal }
            field[:required] = true if attributes[:required]
            field[:invalid] = true if error
            with_error(component, scope, renderer, renderer.component(Poetry::Ui::Field::Component, field) { box })
          end

          # `filterable` picks through a Combobox (single or multiple); chips
          # lay the choices out as a wrapping row; the default is a radio
          # group or a checkbox list.
          def render_choice_picker(component, scope, renderer)
            choice = Choice.new(options: Array(component["options"]).grep(Hash),
                                path: renderer.surface.binding_path(component["value"]),
                                selected: Array(renderer.resolve(component["value"], scope)).map(&:to_s),
                                label: accessible_label(component, scope, renderer))
            multiple = component["variant"] == "multipleSelection"
            chips = component["displayStyle"] == "chips"
            control = if component["filterable"] == true
                        choice_combobox(choice, multiple, scope, renderer)
                      elsif multiple
                        choice_boxes(choice, chips, scope, renderer)
                      else
                        attributes = keyed(component, scope, renderer,
                                           { label: choice.label, value: choice.selected.first })
                        if chips
                          attributes[:orientation] = :horizontal
                          attributes[:class] = CHIPS
                        end
                        attributes[:name] = renderer.input_name(choice.path, scope) if choice.path
                        renderer.component(Poetry::Ui::RadioGroup::Component, attributes) do |group|
                          choice.options.each do |option|
                            group.with_item(label: renderer.text(option["label"], scope), value: option["value"].to_s)
                          end
                          nil
                        end
                      end
            with_error(component, scope, renderer, control)
          end

          # A choice as a combobox, single or multiple, with its options.
          def choice_combobox(choice, multiple, scope, renderer)
            attributes = { multiple: multiple, placeholder: choice.label, aria: { label: choice.label },
                           value: multiple ? choice.selected : choice.selected.first }
            attributes[:name] = renderer.input_name(choice.path, scope) if choice.path
            renderer.component(Poetry::Ui::Combobox::Component, attributes) do |combobox|
              choice.options.each do |option|
                combobox.with_item(value: option["value"].to_s) { renderer.text(option["label"], scope) }
              end
              nil
            end
          end

          # A checkbox per option under one list name, each beside its
          # visible label (paired by `for`); the leading empty value keeps
          # "nothing checked" submittable. Chips lay the rows out as pills.
          def choice_boxes(choice, chips, scope, renderer)
            name = choice.path && "#{renderer.input_name(choice.path, scope)}[]"
            items = [renderer.view.tag.legend(choice.label, class: "mb-2 text-sm font-medium")]
            items << renderer.view.hidden_field_tag(name, "", id: nil) if name
            choice.options.each do |option|
              value = option["value"].to_s
              id = "#{renderer.stable_key(value)}-box"
              attributes = { id: id, value: value, checked: choice.selected.include?(value) }
              attributes[:name] = name if name
              box = renderer.component(Poetry::Ui::Checkbox::Component, attributes, suffix: value)
              label = renderer.component(Poetry::Ui::Label::Component, { for_id: id }, suffix: "#{value}-label") do
                renderer.text(option["label"], scope)
              end
              items << renderer.view.tag.div(renderer.view.safe_join([box, label]), class: "flex items-center gap-3")
            end
            renderer.view.tag.fieldset(renderer.view.safe_join(items), class: chips ? CHIPS : "flex flex-col gap-2")
          end

          # Renders a Slider component as a bound slider within its bounds.
          def render_slider(component, scope, renderer)
            path = renderer.surface.binding_path(component["value"])
            min = component["min"].is_a?(Numeric) ? component["min"] : 0
            max = component["max"].is_a?(Numeric) ? component["max"] : 100
            value = renderer.resolve(component["value"], scope)
            label = accessible_label(component, scope, renderer)
            attributes = { label: label, min: min, max: max, value: value.is_a?(Numeric) ? value : min }
            attributes[:name] = renderer.input_name(path, scope) if path
            steps = component["steps"]
            attributes[:step] = step_size(min, max, steps) if steps.is_a?(Integer) && steps.positive?
            keyed(component, scope, renderer, attributes)
            with_error(component, scope, renderer, renderer.component(Poetry::Ui::Slider::Component, attributes))
          end

          # A control's label: its own, else its accessibility label, else its
          # id in words, since Poetry's form controls need an accessible name.
          def accessible_label(component, scope, renderer)
            label = renderer.text(component["label"], scope)
            return label unless label.empty?

            renderer.aria_label(component, scope) || component["id"].to_s.tr("_", " ")
          end

          # The slider step for a range and a step count, an integer when it divides evenly.
          def step_size(min, max, steps)
            size = (max - min).to_f / steps
            size == size.floor ? size.to_i : size
          end

          # Renders a DateTimeInput component as a bound date, time or datetime input.
          def render_date_time_input(component, scope, renderer)
            path = renderer.surface.binding_path(component["value"])
            type = if component["enableTime"] && component["enableDate"] then "datetime-local"
                   elsif component["enableTime"] then "time"
                   else "date"
                   end
            attributes = { id: renderer.control_id(component, scope), type: type,
                           value: renderer.text(component["value"], scope) }
            attributes[:name] = renderer.input_name(path, scope) if path
            %w[min max].each do |bound|
              limit = renderer.text(component[bound], scope)
              attributes[bound.to_sym] = limit unless limit.empty?
            end
            attributes[:required] = true if check_attributes(component, renderer.surface.dialect)[:required]
            keyed(component, scope, renderer, attributes)
            with_error(component, scope, renderer, renderer.component(Poetry::Ui::Input::Component, attributes))
          end

          # A component's list of check rules, read from the key its
          # surface's version writes it under; nil when it carries none.
          def rules(component, dialect)
            list = dialect.envelope(component, "checks")
            list.is_a?(Array) ? list : nil
          end

          # A v0.9 TextField's validationRegexp as the input's native
          # pattern, the way a regex check's is written: a pattern the
          # dialect or its safety check refuses gives none, and the one it
          # accepts lets anything stand around a match, as the check
          # searches (RegexSubset.native).
          def validation_pattern(regexp)
            RegexSubset.native(regexp) if regexp.is_a?(String)
          end

          # The checks the browser can enforce as constraint attributes.
          def check_attributes(component, dialect)
            attributes = {}
            Array(rules(component, dialect)).each do |check|
              condition = check.is_a?(Hash) ? Checks.condition(check, dialect) : nil
              name = dialect.call_name(condition) or next

              args = condition["args"].is_a?(Hash) ? condition["args"] : {}
              case name
              when "required" then attributes[:required] = true
              when "regex"
                native = args["pattern"].is_a?(String) ? RegexSubset.native(args["pattern"]) : nil
                attributes[:pattern] = native if native
              when "length"
                attributes[:minlength] = args["min"] if args["min"].is_a?(Integer)
                attributes[:maxlength] = args["max"] if args["max"].is_a?(Integer)
              when "email" then attributes[:type] = :email
              when "numeric" then attributes[:inputmode] = "decimal"
              end
            end
            attributes
          end
        end
      end
    end
  end
end
