# frozen_string_literal: true

module Poetry
  module Ui
    # A link to the inbox an email just went to.
    module InboxLink
      # The "open your inbox" step of a page that says "check your email":
      # from the address the message went to, it names the provider
      # (jane@gmail.com is Gmail) and links to that provider's web inbox,
      # with a line naming the sender and saying to look in spam if the
      # message isn't in the inbox. Every inbox address is one the provider
      # documents; none documents an address that opens a search, so the
      # link opens the inbox. It is built on the server, with no script and
      # no request to anyone else. provider: :auto also reads the domain's
      # mail servers, so an address on a company's own domain hosted by
      # Google or Microsoft gets its link too. Where no inbox can be named
      # it renders a plain line and the sender's address to copy.
      #
      # @example On the page after sign-up
      #   render Poetry::Ui::InboxLink::Component.new(email: user.email_address, from: "hello@example.com")
      # @example As a link in a banner, reading the domain's mail servers
      #   render Poetry::Ui::InboxLink::Component.new(email: @email, from: "hello@example.com",
      #                                               provider: :auto, variant: :inline)
      class Component < Poetry::Core::Component
        # The closed vocabulary for the variant axis.
        VARIANTS = %i[button inline].freeze
        # What provider: takes: :auto or a provider's key.
        PROVIDERS = [:auto, *Poetry::Ui::Inboxes::PROVIDERS.map(&:key)].freeze

        # Projected into the registry, llms.txt, and the agent surface.
        AGENT_RULES = [
          "Put poetry_inbox_link on every page that says \"check your email\": after sign-up, a password " \
          "reset, an email confirmation or a sign-in link (the notice pages Rails' authentication generator " \
          "and Devise render).",
          "email: is the address the message went to; from: is the address it was sent from, named in the " \
          "line under the link so the message can be found (pass the mailer's own, such as " \
          "ApplicationMailer.default[:from]).",
          "The link opens the provider's inbox, never a search: no provider documents a search address.",
          "provider: :auto also reads the domain's mail servers (one DNS lookup, cached), so a company " \
          "address hosted by Google or Microsoft gets a link; leave it out to decide from the address alone.",
          "Where no inbox can be named it renders a plain line and the sender's address to copy: keep it on " \
          "the page rather than hiding the step.",
          "The link opens a new tab and says so to assistive technology; never add target or rel by hand."
        ].freeze

        style :variant, default: :button, required: true, variants: VARIANTS,
                        doc: ":button is a full-width button for a card; :inline is a link for a banner or a " \
                             "sentence."

        option :email, :string, required: true, doc: "The address the email went to; its domain names the provider."
        option :from, :string,
               doc: "The address the email was sent from, named under the link; \"Acme <hello@acme.com>\" " \
                    "reads as hello@acme.com."
        option :provider, :symbol,
               doc: "nil names the provider from the address; :auto also reads the domain's mail servers; a " \
                    "provider's key (:gmail, :outlook) names that one."
        option :label, :string, doc: "The link's text; defaults to \"Open\" and the provider's name."
        option :fallback, :string,
               doc: "The line shown when no inbox can be named; defaults to one that names the sender."

        validates :provider, inclusion: { in: PROVIDERS }, allow_nil: true

        part "inbox-link", "The root - data-provider names the provider found, and is absent when none was",
             states: {
               "data-variant" => { condition: "always - the resolved variant", values: VARIANTS.map(&:to_s) },
               "data-provider" => { condition: "when a provider was named - its key",
                                    values: Poetry::Ui::Inboxes::PROVIDERS.map { |entry| entry.key.to_s } }
             }
        part "inbox-link-hint", "The line under the link naming the sender - renders when from: is given"
        part "inbox-link-fallback", "The plain line rendered when no inbox can be named, before the sender's " \
                                    "address to copy"

        # The provider the address names, or nil.
        #
        # @return [Poetry::Ui::Inboxes::Provider, nil]
        def inbox
          return @inbox if defined?(@inbox)

          @inbox = Poetry::Ui::Inboxes.find(email: email, provider: provider)
        end

        # The address the link opens.
        #
        # @return [String, nil]
        # @api private
        def href
          inbox&.href(email: email)
        end

        # The link's visible text.
        #
        # @return [String]
        # @api private
        def link_text
          label.presence || t("poetry.inbox_link.open", provider: inbox.name)
        end

        # The sender's bare address: "Acme <hello@acme.com>" is
        # hello@acme.com.
        #
        # @return [String, nil]
        # @api private
        def sender = Poetry::Ui::Inboxes.address(from)

        # The line under the link, naming the sender.
        #
        # @return [String]
        # @api private
        def hint_text = t("poetry.inbox_link.hint", from: sender)

        # The fallback line's text.
        #
        # @return [String]
        # @api private
        def fallback_text
          return fallback if fallback.present?

          sender ? t("poetry.inbox_link.fallback", from: sender) : t("poetry.inbox_link.fallback_unnamed")
        end

        # The words assistive technology hears after the link's text.
        #
        # @return [String]
        # @api private
        def new_tab_text = t("poetry.inbox_link.new_tab")

        # The id of the sender's address to copy, from the address itself:
        # the same on every render, so a cached page keeps it.
        #
        # @return [String]
        # @api private
        def sender_field_id = "inbox-link-sender-#{Digest::SHA256.hexdigest(sender)[0, 12]}"

        # The accessible name of the sender's address to copy.
        #
        # @return [String]
        # @api private
        def sender_label = t("poetry.inbox_link.sender")

        # The provider's logo when poetry-simple_icons is installed and has
        # it, else the active icon set's mail icon, else none: a name and
        # the library to draw it from.
        #
        # @return [Array(Symbol, Symbol), nil]
        # @api private
        def icon
          brand = inbox&.icon
          if brand && Poetry::Core::Icons.registry.key?(:simple_icons) &&
             Poetry::Core::Icons.registry[:simple_icons].include?(brand)
            return [brand, :simple_icons]
          end

          [:mail, nil] if Poetry::Core::Icons.set.include?(:mail)
        rescue Poetry::Core::Error
          nil
        end

        # The root's attributes: this component's markup over the core default.
        def root_attributes
          super({ "data-variant" => variant, "data-provider" => inbox&.key })
        end
      end
    end
  end
end
