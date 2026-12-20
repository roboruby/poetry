# frozen_string_literal: true

module Poetry
  module Ui
    # The Icon family - inline SVG icons from the configured icon set.
    module Icon
      # The Icon component: template-less, rendering an icon's vendored,
      # pre-sanitized inner markup from the configured icon set
      # (`Poetry::Core::Config.current.icon_library`, Lucide by default
      # via poetry-lucide; override per render with `library:`).
      #
      # The ARIA contract:
      # - `label:` given  -> standalone/informative: role="img" + aria-label
      # - no `label:`     -> decorative: aria-hidden="true" + focusable="false"
      #
      # @example A decorative icon inside a labeled control
      #   render Poetry::Ui::Icon::Component.new(name: :plus)
      class Component < Poetry::Core::Component
        # Projected into the registry, llms.txt, and the agent surface.
        AGENT_RULES = [
          "Icons are decorative by default (aria-hidden); pass label: when the icon stands alone.",
          "Never inline raw <svg> markup where an icon exists - use poetry_icon."
        ].freeze

        option :name, :symbol, required: true, format: :"icon-name",
                               doc: "The icon's name in the active set. format: :\"icon-name\" is the " \
                                    "machine-readable value contract: the registry carries it, and literal names are " \
                                    "validated against the icon set statically - a misspelled name is caught before " \
                                    "it can crash a render."
        option :label, :string,
               doc: "The accessible name - given, the icon is standalone (role=img); absent, it is decorative " \
                    "(aria-hidden)."
        option :library, :symbol,
               doc: "Per-render icon set override, by its library key (:tabler, :phosphor_bold); defaults " \
                    "to Poetry::Core::Config.current.icon_library."

        validate :icon_must_exist

        part "icon", "The <svg> root itself - the vendored icon markup renders inside; " \
                     "ARIA (label: vs decorative) rides here"

        # The problems a host can meet with it, on its docs page and in its full contract.
        troubleshoot "`poetry_icon(:check)` raises ArgumentError (wrong number of arguments).",
                     "The icon is named with a keyword: `poetry_icon(name: :check)`."

        # Renders the <svg> with the icon's inner markup.
        # @api private
        def call
          # Vendored + sanitized at vendor time (the fetch pipeline) - the
          # inner markup is trusted by construction; render never parses.
          content_tag(:svg, "#{attribution_comment}#{resolved_markup}".html_safe, **svg_attributes.to_attributes)
        end

        private

        # The credit the set's license requires (Solar's CC BY 4.0), as an
        # HTML comment inside the svg: every page that serves the icon carries
        # it. The set refuses text that could break out of a comment.
        def attribution_comment
          text = icon_set.attribution if icon_set.respond_to?(:attribution)
          text ? "<!-- #{text} -->" : ""
        end

        # The icon set the name resolves in.
        def icon_set
          Poetry::Core::Icons.set(library)
        end

        # The missing-icon policy. poetry check catches literal
        # names statically; a DYNAMIC name (a DB value, a user setting) only
        # surfaces here - and a bad one should not 500 production. Dev/test
        # keep the raise (config.raise_on_missing_icon nil = auto via
        # Rails.env.local?); elsewhere the configured fallback renders and
        # config.on_missing_icon fires (per render - dedup is the app's
        # concern). A nil or itself-missing fallback re-raises the original.
        def resolved_markup
          icon_set.fetch(name)
        rescue Poetry::Core::IconNotFound => e
          raise if raise_on_missing_icon?

          config = self.class.config
          config.on_missing_icon&.call(name: name, library: library || config.icon_library, error: e)
          fallback = config.icon_fallback
          raise if fallback.nil?

          begin
            icon_set.fetch(fallback)
          rescue Poetry::Core::IconNotFound
            raise e
          end
        end

        # Whether a missing icon raises: the configured answer, else only in local environments.
        def raise_on_missing_icon?
          configured = self.class.config.raise_on_missing_icon
          return configured unless configured.nil?

          Rails.env.local?
        end

        # Adds a validation error for an unknown icon name, with a suggestion when one is close.
        def icon_must_exist
          return if icon_set.include?(name)

          suggestion = Poetry::Core::Icons.suggest(name, icon_set.names)
          hint = suggestion ? " - did you mean #{suggestion.to_sym.inspect}?" : ""
          errors.add(:name, "unknown icon #{name.inspect} in the " \
                            "#{library || self.class.config.icon_library} set#{hint}")
        end

        # The svg's attributes: the caller's over the defaults and the aria.
        def svg_attributes
          html_attributes.merge_if_not_set(default_svg_attributes.merge(aria_attributes))
        end

        # The default svg attributes: the namespace, then the set's own
        # drawing attributes (Lucide's 24-unit stroke unless the set names
        # its own: a filled set, a 256 grid, a 16px micro set).
        def default_svg_attributes
          # The intrinsic width and height matter: without them a standalone
          # icon fills its container (one once rendered 352px wide); inside
          # components the [&_svg]:size-4 rules still win (CSS beats
          # presentation attributes).
          drawing = if icon_set.respond_to?(:svg_attributes)
                      icon_set.svg_attributes
                    else
                      Poetry::Core::Icons::DEFAULT_SVG_ATTRIBUTES
                    end
          { "xmlns" => "http://www.w3.org/2000/svg", **drawing, "data-slot" => "icon", **component_data_attributes }
        end

        # The aria attributes: an image role with its label, else hidden.
        def aria_attributes
          if label.present?
            { "role" => "img", "aria-label" => label }
          else
            { "aria-hidden" => "true", "focusable" => "false" }
          end
        end
      end
    end
  end
end
