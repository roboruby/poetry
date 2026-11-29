# frozen_string_literal: true

require "digest"
require "json"

module Poetry
  module Figma
    # The build plan: everything the Figma plugin needs to build or update a
    # library, as one JSON document. It is deterministic - the same code
    # and theme produce the same bytes - and every object in it carries a
    # stable id and a content hash. The applier finds each object in the
    # file by its id and skips it when the hash matches, so applying the
    # same plan twice changes nothing.
    #
    # @example
    #   plan = Poetry::Figma::Plan.new(theme: "default")
    #   plan.component(id: "poetry/ui/badge", name: "Badge", ...)
    #   File.write("plan.json", plan.to_json)
    class Plan
      # The plan format's version; the applier refuses a plan it does not know.
      FORMAT = 1

      # @param theme [String] the theme the plan was rendered in
      # @param poetry [String] the Poetry version
      # @param mode [String] the color mode it was rendered in (light or dark)
      def initialize(theme:, poetry:, mode: "light")
        @theme = theme
        @mode = mode
        @poetry = poetry
        @collections = []
        @text_styles = {}
        @icons = {}
        @components = []
        @warnings = []
        @contrast = []
        @screens = []
      end

      # Adds a variable collection (see {Tokens}).
      def collection(collection)
        @collections << collection
        self
      end

      # Adds the text styles the compiler found.
      def text_styles(styles)
        @text_styles.merge!(styles)
        self
      end

      # Adds icons: name => svg markup.
      def icons(icons)
        @icons.merge!(icons)
        self
      end

      # Adds the contrast pairs a designer's color edits are checked against in
      # the plugin (see {Tokens.contrast_pairs}).
      def contrast(pairs)
        @contrast.concat(pairs)
        self
      end

      # Adds a screen: a page of the app as a frame of the library's
      # instances (see {ScreenCompiler}), built on the file's Screens page.
      #
      # @param id [String] stable across captures, e.g. "screen/pricing@1440"
      # @param name [String] the frame's name
      # @param width [Integer] the breakpoint it was rendered at
      # @param tree [Hash] the screen's FRAME spec
      def screen(id:, name:, width:, tree:)
        @screens << { "id" => id, "name" => name, "width" => width, "tree" => tree }
        self
      end

      # Adds warnings, one line each.
      def warnings(lines)
        @warnings.concat(lines)
        self
      end

      # Adds a component (a set of variants, or one component when it has a single variant).
      #
      # @param id [String] the registry path, e.g. "poetry/ui/button"
      # @param name [String] the name Figma shows
      # @param axes [Array<Hash>] [{"name", "values", "default"}]
      # @param variants [Array<Hash>] [{"props" => {axis => value}, "tree" => node}]
      # @param description [String]
      # @param docs [String, nil] the documentation page
      # @param properties [Array<Hash>] the TEXT, SLOT and INSTANCE_SWAP properties
      # @param code [Hash, nil] how an instance becomes ERB (see {Erb}); outside the variants' hashes
      # @param [Array<Object>] interactions
      def component(id:, name:, axes:, variants:, description:, docs: nil, properties: [], code: nil,
                    interactions: [])
        entry = {
          "id" => id, "name" => name, "description" => description, "docs" => docs,
          "axes" => axes.map { |axis| axis.slice("name", "values", "default") }, "properties" => properties,
          "code" => code,
          "variants" => variants.map do |variant|
            key = variant_key(axes, variant["props"])
            body = { "props" => variant["props"], "tree" => variant["tree"] }
            out = body.merge("id" => "#{id}##{key}", "key" => key, "hash" => digest(body))
            # The ids this variant had before (a plan with fewer axes); the plugin updates that node.
            out["aliases"] = variant["aliases"].map { |old| "#{id}##{old}" } if variant["aliases"]
            out
          end
        }
        # Prototype interactions between the variants ("change to"), applied once the set exists.
        entry["interactions"] = interactions unless interactions.empty?
        @components << entry
        self
      end

      # The plan as a Hash.
      #
      # @return [Hash]
      def to_h
        body = {
          "collections" => @collections,
          "textStyles" => @text_styles.sort.map { |name, style| style.merge("id" => "text/#{name}", "name" => name) },
          "icons" => @icons.sort.map { |name, svg| { "id" => "icon/#{name}", "name" => "icon/#{name}", "svg" => svg } },
          "components" => @components
        }
        body["contrast"] = @contrast unless @contrast.empty?
        body["screens"] = @screens unless @screens.empty?
        { "format" => FORMAT, "poetry" => @poetry, "theme" => @theme, "mode" => @mode, "hash" => digest(body),
          "warnings" => @warnings }
          .merge(body)
      end

      # The plan as JSON.
      #
      # @return [String]
      def to_json(*)
        JSON.pretty_generate(to_h)
      end

      # Figma's name for a variant: "variant=outline, size=sm", in axis order.
      #
      # @return [String]
      def variant_key(axes, props)
        return "default" if axes.empty?

        axes.map { |axis| "#{axis["name"]}=#{props.fetch(axis["name"])}" }.join(", ")
      end

      private

      def digest(value)
        Digest::SHA256.hexdigest(JSON.generate(value))[0, 16]
      end
    end
  end
end
