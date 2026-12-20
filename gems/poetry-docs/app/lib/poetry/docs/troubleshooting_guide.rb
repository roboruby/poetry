# frozen_string_literal: true

module Poetry
  module Docs
    # The Troubleshooting guide (/troubleshooting): problems with the install
    # itself, each as you see it, with its fix and the check that catches it
    # if one does; then every component's problems, read from the
    # registries' troubleshooting facts, each linked to the page that has it.
    # The page and its markdown twin both read this module.
    module TroubleshootingGuide
      # One problem with the install: its anchor, what you see, the fix,
      # and the check that catches it (nil when none does).
      Problem = Data.define(:id, :symptom, :fix, :check)

      INSTALL = [
        Problem.new(
          id: "styles-vanish",
          symptom: "Poetry's styling disappears in development, and a full build brings it back.",
          fix: "The Tailwind watcher rebuilds as files change, and its quick rebuild does not pick up a class added " \
               "to a Ruby file (a helper, a component class); a watcher has also been seen writing a stylesheet " \
               "without Poetry's component rules. Run `bin/rails tailwindcss:build`, or restart the server, and the " \
               "full build puts them back, and rebuild the same way after adding a class to a Ruby file.",
          check: nil
        ),
        Problem.new(
          id: "controllers-dead",
          symptom: "No component responds: menus, dialogs and tabs do nothing.",
          fix: "A JavaScript module the page imports failed to load (a 404 or an error in the browser console), and " \
               "a module whose import fails stops everything that imports it, so Stimulus never registers Poetry's " \
               "controllers. Open the console, find the failed request, and fix its pin (`bin/importmap json` lists " \
               "them). Import by the pinned name, never by a relative path.",
          check: nil
        ),
        Problem.new(
          id: "csp-styles",
          symptom: "Progress bars stay empty and the sidebar ignores its width, with Content Security Policy " \
                   "errors in the console.",
          fix: "Poetry's components write style attributes, and the policy refuses them. Allow them in " \
               "`config/initializers/content_security_policy.rb`: `policy.style_src_attr :unsafe_inline`.",
          check: "`bin/poetry doctor` (its csp line)"
        ),
        Problem.new(
          id: "no-preflight",
          symptom: "Components render slightly off: a button keeps the browser's background or border, a heading " \
                   "inside one changes size, a table gains gaps between its cells.",
          fix: "Your Tailwind entry leaves out preflight, and Poetry's components lean on it: the border and padding " \
               "reset, transparent form controls, inherited heading sizes, collapsed tables. Even behind a modern " \
               "reset, two thirds of the components' reference pictures render differently without it. Run " \
               "`bin/rails g poetry:install --no-preflight`: it adds Poetry's reset floor, preflight at zero " \
               "specificity, so any rule of your own still wins.",
          check: nil
        ),
        Problem.new(
          id: "class-loses",
          symptom: "A class you pass to a component does nothing.",
          fix: "The component sets that property under a state or a variant (`data-vertical:self-stretch`, " \
               "`data-open:`), and a variant outranks a plain class. Write yours under the same variant, " \
               "`class: \"data-vertical:self-center\"`, and it replaces the component's. First check that the " \
               "compiled stylesheet has your class at all: Tailwind writes only the classes it finds in your files.",
          check: nil
        ),
        Problem.new(
          id: "shared-tokens",
          symptom: "A Poetry component paints in one of your app's colours, or its corners change size.",
          fix: "Your app defines a token Poetry's theme also uses (`--primary`, `--radius-sm`), and your " \
               "declaration wins everywhere, Poetry's components included. That is by design: rename yours when " \
               "it means something else, keep it when it means the same.",
          check: "`bin/rails poetry:check` (a token-collision warning for each shared name; the installer lists " \
                 "them too)"
        )
      ].freeze

      module_function

      # Each catalog entry that has troubleshooting, with its entries.
      #
      # @return [Array<Array(DocsCatalog::Entry, Array<Hash>)>]
      def components
        DocsCatalog.all.filter_map do |entry|
          troubles = DocsCatalog.troubleshooting_for(entry.section, entry.slug)
          [ entry, troubles ] if troubles.any?
        end
      end

      # The guide as markdown, the twin of the page.
      #
      # @param entry [DocsCatalog::Entry] the guide's catalog entry
      # @return [String]
      def markdown(entry)
        install = INSTALL.map do |problem|
          check = problem.check ? " Caught by #{problem.check}." : ""
          "### #{problem.symptom}\n\n#{problem.fix}#{check}"
        end
        by_component = components.map do |item, troubles|
          lines = troubles.map { |trouble| "- **#{trouble["symptom"]}** #{trouble["fix"]}" }
          "### [#{item.title}](#{item.path}.md)\n\n#{lines.join("\n")}"
        end
        [ "# #{entry.title}", entry.description, "## Your install", *install, "## Components", *by_component ]
          .join("\n\n") << "\n"
      end
    end
  end
end
