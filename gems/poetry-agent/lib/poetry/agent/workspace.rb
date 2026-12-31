# frozen_string_literal: true

require "cgi"
require_relative "a2ui"
require_relative "apps"

module Poetry
  module Agent
    # The screens a model composes inside an app, whichever library asks the
    # model. A screen is an A2UI surface: a flat list of components from a
    # catalog and a data model they read. The model never writes markup or
    # Ruby, so nothing it sends is run.
    #
    # The app keeps the messages a workspace accepted and hands them back to
    # rebuild it; no HTML is stored. A change is tried on a copy first: the
    # names and required properties are checked, the session applies it, and
    # the changed surface is rendered once to hear what Poetry refuses. A
    # {Change} that is not `ok?` leaves the workspace as it was and says why
    # in words for the model; one that is carries the messages to store.
    #
    # @example In a tool a model calls
    #   workspace = Poetry::Agent::Workspace.new(chat.workspace_events)
    #   change = workspace.render(surface_id: "late-orders", title: "Late orders", components: components, data: data)
    #   chat.store(change) if change.ok?
    #   change.to_h # => what the model reads back
    class Workspace
      # What a surface id looks like.
      SURFACE_ID = /\A[a-z0-9][a-z0-9_-]{0,63}\z/
      # The warnings that mean a component could not be drawn at all.
      REFUSED = /unknown component/

      # A stored message with the title it gave its surface, as an accepted change adds it to {#entries}.
      Entry = Struct.new(:payload, :title)

      # A surface with the title the model gave it.
      Tile = Struct.new(:surface, :title) do
        # The surface's id.
        # @return [String]
        def id
          surface.id
        end

        # The DOM id for the element around the surface and its title.
        # @return [String]
        def dom_id
          "tile-#{id}"
        end

        # The title, else the id in words.
        # @return [String]
        def heading
          title.presence || id.tr("-_", "  ").capitalize
        end
      end

      # What came of a change: the messages to store when it was accepted,
      # or what was wrong with it.
      Change = Struct.new(:messages, :title, :added, :changed, :removed, :errors, :warnings, keyword_init: true) do
        # Whether the workspace took the change.
        # @return [Boolean]
        def ok?
          errors.empty?
        end

        # The answer for the model.
        # @return [Hash]
        def to_h
          return { "ok" => false, "errors" => errors } unless ok?

          { "ok" => true, "surfaces" => added + changed + removed, "warnings" => warnings.presence }.compact
        end
      end

      # A pressed button: the values the person's form wrote, to store, and
      # the event it sends (`name` and `context`) and that event as a turn for
      # the model; or the checks that failed.
      Press = Struct.new(:surface, :messages, :errors, :event, :text, keyword_init: true) do
        # Whether every check passed.
        # @return [Boolean]
        def ok?
          errors.empty?
        end
      end

      # Renders a surface to hear what Poetry refuses.
      class Probe
        # What could not be drawn, in render order.
        # @return [Array<String>]
        attr_reader :warnings

        # A trial of one surface.
        # @param surface [A2UI::Surface]
        def initialize(surface)
          @surface = surface
          @warnings = []
        end

        # Rails renders any object that answers this through a view of the renderer's.
        # @param view [Object] the view context
        # @return [String] the surface's HTML
        def render_in(view, **)
          renderer = A2UI::Renderer.new(@surface, view: view)
          renderer.call.tap { @warnings.concat(renderer.warnings) }
        end

        # The format Rails asks a renderable for.
        # @return [Symbol]
        def format
          :html
        end
      end
      private_constant :Probe

      # The messages accepted so far, the stored ones first.
      # @return [Array<#payload, #title>]
      attr_reader :entries
      # The catalog the surfaces are composed with.
      # @return [A2UI::Catalogs::Workspace]
      attr_reader :catalog
      # The surfaces as the messages leave them.
      # @return [A2UI::Session]
      attr_reader :session

      # A workspace rebuilt from what an app stored.
      # @param events [Enumerable<#payload, #title>] the stored messages, oldest first
      # @param catalog [A2UI::Catalogs::Workspace] what the model composes with
      # @param results [#call, nil] a tool's latest result as a Hash, by the
      #   tool's name, for data given as `{ "fromTool", "key" }`; nil where it has none
      # @param renderer [#render, nil] what renders a surface to try it (see {Apps.renderer});
      #   the application's controller, when the app's own components need its helpers
      def initialize(events = [], catalog: A2UI::Catalogs::Workspace.new, results: nil, renderer: nil)
        @entries = events.to_a
        @catalog = catalog
        @results = results
        @renderer = renderer
        @session = replay(@entries)
      end

      # The live surfaces with their titles, oldest first.
      # @return [Array<Tile>]
      def tiles
        session.surfaces.keys.map { |id| tile(id) }
      end

      # One surface with its title, or nil.
      # @param surface_id [String]
      # @return [Tile, nil]
      def tile(surface_id)
        surface = session.surface(surface_id) or return
        named = entries.reverse_each.find { |entry| entry.title.present? && about?(entry.payload, surface_id) }
        Tile.new(surface, named&.title)
      end

      # Puts a surface on the workspace, in place of one with the same id.
      # @param surface_id [String] letters, digits, `-` and `_`
      # @param title [String] what stands above it
      # @param components [Array<Hash>] the flat component list, one of them `root`
      # @param data [Hash, nil] the data model
      # @return [Change]
      def render(surface_id:, title:, components:, data: nil)
        id = normal_id(surface_id)
        unless SURFACE_ID.match?(id)
          return refused("surface_id is up to 64 letters, digits, - or _, such as late-orders")
        end

        components = list(components)
        errors = components_errors(components)
        errors << "one component must have the id \"root\"" if components.none? { |entry| entry["id"] == "root" }
        data = resolved(data, errors)
        return refused(*errors) if errors.any?

        messages = [message("createSurface", "surfaceId" => id, "catalogId" => catalog.id, "sendDataModel" => true,
                                             "dataModel" => data, "components" => components)]
        messages.unshift(message("deleteSurface", "surfaceId" => id)) if session.surface(id)
        attempt(messages, title)
      end

      # Changes a surface in place: components by id, top-level keys of its
      # data, its title. What is not named stays.
      # @param surface_id [String]
      # @param components [Array<Hash>, nil] components to add or replace
      # @param data [Hash, nil] keys to set in the data model
      # @param title [String, nil] a new title
      # @return [Change]
      def update(surface_id:, components: nil, data: nil, title: nil)
        id = normal_id(surface_id)
        surface = session.surface(id)
        return missing(id) unless surface

        components = list(components)
        errors = components_errors(components)
        data = resolved(data, errors)
        return refused(*errors) if errors.any?

        messages = data.map do |key, value|
          message("updateDataModel", "surfaceId" => id, "path" => A2UI::Pointer.build([key]), "value" => value)
        end
        messages.unshift(message("updateComponents", "surfaceId" => id, "components" => components)) if components.any?
        # A title alone rides on the root as it stands.
        messages = [message("updateComponents", "surfaceId" => id, "components" => [surface.root])] if
          messages.empty? && title.present?
        return refused("nothing to change: give components, data or a title") if messages.empty?

        attempt(messages, title)
      end

      # Takes a surface off the workspace.
      # @param surface_id [String]
      # @return [Change]
      def remove(surface_id)
        id = normal_id(surface_id)
        return missing(id) unless session.surface(id)

        attempt([message("deleteSurface", "surfaceId" => id)], nil)
      end

      # Reads a pressed button from its posted form (the renderer's `a2ui`
      # parameters). Only values bound on the surface are written.
      # @param surface_id [String]
      # @param source [String] the pressed component, as its button's value names it
      # @param values [Hash{String => Object}] the form's values by pointer
      # @return [Press, nil] nil when the surface or the button is not there, or sends the model nothing
      def press(surface_id:, source:, values: {})
        trial = replay(entries)
        action = trial.action(surface_id: surface_id, source: source, values: values)
        return unless action
        return Press.new(surface: action.surface, messages: [], errors: action.errors) if action.errors.present?
        return unless action.valid?

        surface = action.surface
        paths = surface.inputs.map { |input| input[:path] } & values.keys
        messages = paths.map do |path|
          message("updateDataModel", "surfaceId" => surface.id, "path" => path,
                                     "value" => A2UI::Pointer.get(surface.data, path))
        end
        event = action.message["action"]
        text = turn(tile(surface.id), surface, source, event)
        accept(messages, nil, trial)
        Press.new(surface: surface, messages: messages, errors: {}, event: event.slice("name", "context"), text: text)
      end

      # What a model must know to compose: how a surface is written, how data
      # reaches it, what a pressed button sends, and the vocabulary. Goes in
      # the system prompt beside the app's own instructions.
      # @return [String]
      def instructions
        self.class.instructions(catalog)
      end

      class << self
        # {#instructions}, for a catalog.
        # @param catalog [A2UI::Catalogs::Workspace]
        # @return [String]
        def instructions(catalog = A2UI::Catalogs::Workspace.new)
          <<~TEXT
            ## The workspace
            You build screens beside this conversation with three tools: render_surface puts a surface up (or replaces the
            one with that id), update_surface changes one in place, remove_surface takes one down. Refine a surface about
            the same subject with update_surface instead of adding a near duplicate, and keep ids stable and descriptive,
            such as late-orders or customer-42. A tool that answers "ok": false changed nothing: fix what it names and
            call it again. Warnings name parts that were not drawn as asked.

            A surface is a flat list of components, each with an id and a component name. Exactly one has the id "root",
            and a parent names its children by id. Good shapes:
            - Figures: a Grid of Stats, then a Card around a Chart, then a Table.
            - One record: a Card around a Column of Metadata, a Table of what belongs to it and a Row of Buttons.
            - A filter: fields bound to data paths and a primary Button whose event context binds the same paths.
            Text and titles are plain characters: write & and <, never HTML entities.

            ## Data
            Table rows and chart data go in the surface's data model, and a component binds to them: { "@path": "/rows" }.
            Never retype what a tool returned. Set the data key to { "fromTool": "<tool name>", "key": "rows" } and that
            tool's latest result is copied in; a key with dots reaches inside the result, such as "totals.by_month". Never
            invent a figure: every one comes from a tool's result.

            ## Buttons
            A pressed Button reaches you as the person's message, such as: Pressed "Show orders" in Customers
            (show_orders {"customer_id":42}). Take it as a request: call the tools you need, then update or render a surface.

            ## Components
            #{catalog.prompt}
          TEXT
        end

        # The JSON schema of the render tool's arguments: `surface_id`, `title`, `components` and `data`.
        # @param catalog [A2UI::Catalogs::Workspace]
        # @return [Hash]
        def render_schema(catalog = A2UI::Catalogs::Workspace.new)
          { "type" => "object", "additionalProperties" => false, "required" => %w[surface_id title components],
            "properties" => {
              "surface_id" => { "type" => "string", "description" => "Stable id such as late-orders or customer-42" },
              "title" => { "type" => "string", "description" => "Short heading shown above the surface" },
              "components" => components_schema(catalog, "Flat list; exactly one has the id \"root\""),
              "data" => data_schema("The data model the components bind to")
            } }
        end

        # The JSON schema of the update tool's arguments, all but `surface_id` optional.
        # @param catalog [A2UI::Catalogs::Workspace]
        # @return [Hash]
        def update_schema(catalog = A2UI::Catalogs::Workspace.new)
          { "type" => "object", "additionalProperties" => false, "required" => %w[surface_id],
            "properties" => {
              "surface_id" => { "type" => "string", "description" => "The surface to change" },
              "title" => { "type" => "string", "description" => "A new heading, when it changes" },
              "components" => components_schema(catalog, "Components to add, or to replace whole by id; the rest stay"),
              "data" => data_schema("Top-level keys to set in the data model; the rest stay")
            } }
        end

        private

        # A component list's schema. What each component takes is in the instructions.
        def components_schema(catalog, description)
          { "type" => "array", "description" => description,
            "items" => { "type" => "object", "additionalProperties" => true, "required" => %w[id component],
                         "properties" => { "id" => { "type" => "string" },
                                           "component" => { "type" => "string",
                                                            "enum" => catalog.component_names } } } }
        end

        # A data model's schema.
        def data_schema(description)
          { "type" => "object", "additionalProperties" => true,
            "description" => "#{description}. A value of { fromTool, key } copies that key from the tool's " \
                             "latest result." }
        end
      end

      private

      # A session with messages applied to it.
      def replay(entries)
        A2UI::Session.new(catalogs: { catalog.id => catalog }).tap { |fresh| fresh.apply_all(entries.map(&:payload)) }
      end

      # Tries messages on a copy, and takes them when nothing refuses them.
      def attempt(messages, title)
        trial = replay(entries)
        known = trial.errors.size
        touched = trial.apply_all(messages)
        errors = trial.errors.drop(known).map { |entry| entry["error"].values_at("path", "message").compact.join(" ") }
        return refused(*errors) if errors.any?

        warnings = touched.filter_map { |id| trial.surface(id) }.flat_map { |surface| probe(surface) }
        lost = warnings.grep(REFUSED)
        return refused(*lost) if lost.any?

        before = session.surfaces.keys
        title = title.present? ? CGI.unescapeHTML(title.to_s).strip : nil
        accept(messages, title, trial)
        live, removed = touched.partition { |id| trial.surface(id) }
        Change.new(messages: messages, title: title, added: live - before, changed: live & before, removed: removed,
                   errors: [], warnings: warnings)
      end

      # Makes a tried session the workspace's own.
      def accept(messages, title, trial)
        @entries += messages.map { |payload| Entry.new(payload, title) }
        @session = trial
      end

      # What a render of the surface could not draw.
      def probe(surface)
        trial = Probe.new(surface)
        (@renderer || Apps.renderer).render(trial)
        trial.warnings
      end

      # What the catalog finds wrong with a component list.
      def components_errors(components)
        components.flat_map { |component| catalog.problems(component) }
      end

      # The component objects of what a model sent, with string keys.
      def list(components)
        Array(components.is_a?(Hash) ? [components] : components).grep(Hash).map(&:deep_stringify_keys)
      end

      # The data model with each `{ "fromTool", "key" }` replaced by the rows
      # it points at. One that points at nothing is an error: an empty table
      # would tell the reader there are no records.
      def resolved(data, errors)
        return {} unless data.is_a?(Hash)

        data.deep_stringify_keys.transform_values do |value|
          next value unless value.is_a?(Hash) && value["fromTool"].present?

          tool, key = value.values_at("fromTool", "key").map(&:to_s)
          found = result_at(tool, key)
          if found.nil?
            errors << "data: no result of #{tool} has #{key.empty? ? "anything to copy" : "the key #{key.inspect}"}"
          end
          found
        end
      end

      # What a tool's latest result holds under a dotted key.
      def result_at(tool, key)
        result = @results&.call(tool)
        key.split(".").reduce(result) { |node, part| node.is_a?(Hash) ? node.deep_stringify_keys[part] : nil }
      end

      # The person's turn for a pressed button, in words they can read too.
      def turn(tile, surface, source, event)
        # A repeated button's source is its id with the row it is in.
        button = surface.component(source.split("@", 2).first)
        text = surface.component(button["child"]).to_h["text"]
        name = text.is_a?(String) ? A2UI::Markdown.strip(text) : event["name"].humanize
        context = event["context"].presence
        "Pressed \"#{name}\" in #{tile.heading} (#{[event["name"],
                                                    context && JSON.generate(context)].compact.join(" ")})"
      end

      # A v1.0 message.
      def message(kind, **body)
        { "version" => A2UI::Dialect::V1_0.version, kind => body.transform_keys(&:to_s) }
      end

      # Whether a stored message is about a surface. The version beside its
      # body is text, which holds no such key.
      def about?(payload, surface_id)
        payload.values.any? { |body| body["surfaceId"] == surface_id }
      end

      # Models keep a record's id in capitals; ids here have none.
      def normal_id(surface_id)
        surface_id.to_s.strip.downcase
      end

      # A change that leaves the workspace as it was.
      def refused(*errors)
        Change.new(messages: [], added: [], changed: [], removed: [], errors: errors, warnings: [])
      end

      # A change to a surface that is not there.
      def missing(id)
        live = session.surfaces.keys
        refused("no surface #{id.inspect}; #{live.empty? ? "the workspace is empty" : "there is #{live.join(", ")}"}")
      end
    end
  end
end
