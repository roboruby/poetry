# frozen_string_literal: true

require_relative "testing/tester"
require_relative "testing/select"
require_relative "testing/combobox"
require_relative "testing/menu"
require_relative "testing/dialog"
require_relative "testing/checkbox"
require_relative "testing/composer"
require_relative "testing/radio_group"
require_relative "testing/tabs"
require_relative "testing/tree"
require_relative "testing/accordion"
require_relative "testing/data_table"
require_relative "testing/reorderable_list"
require_relative "testing/registration"

module Poetry
  module Ui
    # Consumer-facing interaction testers: drive poetry components
    # through their REAL keyboard/pointer
    # sequences in a Capybara system test and assert against the public
    # attribute contract (data-open, aria-expanded, data-highlighted) -
    # never against markup internals. Each tester is an executable spec of
    # its component's interaction contract; agents are taught to test
    # through them (the usage skill), so generated tests are correct by
    # construction.
    #
    #   require "poetry/ui/testing"
    #
    #   class PlanTest < ApplicationSystemTestCase
    #     include Poetry::Ui::Testing
    #
    #     test "picking a plan" do
    #       visit settings_path
    #       select = poetry_select("#plan")
    #       select.select_option("Pro", via: :keyboard)
    #       assert_equal "pro", select.value
    #     end
    #   end
    #
    # Testers locate parts by data-slot from the root you hand them, and
    # wait with Capybara's own retry discipline - no sleeps. `via:` swaps
    # the ENTIRE event sequence (:mouse clicks, :keyboard focuses the
    # trigger and drives keys), because the two paths exercise different
    # controller seams.
    module Testing
      # Each entry point takes the component ROOT: a CSS selector string
      # or a Capybara node, and an optional session (defaults to
      # Capybara.current_session, or the including test's `page`).

      # A Select tester rooted at the component.
      #
      # @param root [String, Capybara::Node::Element] the component root
      # @param session [Capybara::Session, nil] defaults to the test's
      #   `page` (or Capybara.current_session)
      # @return [Select]
      def poetry_select(root, session: nil)
        Select.new(root, session: session || testing_session)
      end

      # A Combobox tester rooted at the component (single or multiple).
      #
      # @param root [String, Capybara::Node::Element] the component root
      # @param session [Capybara::Session, nil] defaults to the test's
      #   `page` (or Capybara.current_session)
      # @return [Combobox]
      def poetry_combobox(root, session: nil)
        Combobox.new(root, session: session || testing_session)
      end

      # A DropdownMenu tester rooted at the component.
      #
      # @param root [String, Capybara::Node::Element] the component root
      # @param session [Capybara::Session, nil] defaults to the test's
      #   `page` (or Capybara.current_session)
      # @return [Menu]
      def poetry_dropdown_menu(root, session: nil)
        Menu.new(root, session: session || testing_session)
      end

      # A Dialog tester rooted at the component.
      #
      # @param root [String, Capybara::Node::Element] the element carrying
      #   data-component=dialog (trigger + content)
      # @param session [Capybara::Session, nil] defaults to the test's
      #   `page` (or Capybara.current_session)
      # @return [Dialog]
      def poetry_dialog(root, session: nil)
        Dialog.new(root, session: session || testing_session)
      end

      # A Checkbox (or Switch) tester rooted at the control, or at any
      # element holding one (a Field, a table row).
      #
      # @param root [String, Capybara::Node::Element] the control or its holder
      # @param session [Capybara::Session, nil] defaults to the test's
      #   `page` (or Capybara.current_session)
      # @return [Checkbox]
      def poetry_checkbox(root, session: nil)
        Checkbox.new(root, session: session || testing_session)
      end

      # A Composer tester rooted at the component.
      #
      # @param root [String, Capybara::Node::Element] the component root
      # @param session [Capybara::Session, nil] defaults to the test's
      #   `page` (or Capybara.current_session)
      # @return [Composer]
      def poetry_composer(root, session: nil)
        Composer.new(root, session: session || testing_session)
      end

      # A RadioGroup tester rooted at the group, or at any element
      # holding one (a Field, a fieldset).
      #
      # @param root [String, Capybara::Node::Element] the group or its holder
      # @param session [Capybara::Session, nil] defaults to the test's
      #   `page` (or Capybara.current_session)
      # @return [RadioGroup]
      def poetry_radio_group(root, session: nil)
        RadioGroup.new(root, session: session || testing_session)
      end

      # A Tabs tester rooted at the component.
      #
      # @param root [String, Capybara::Node::Element] the component root
      # @param session [Capybara::Session, nil] defaults to the test's
      #   `page` (or Capybara.current_session)
      # @return [Tabs]
      def poetry_tabs(root, session: nil)
        Tabs.new(root, session: session || testing_session)
      end

      # A Tree tester rooted at the component.
      #
      # @param root [String, Capybara::Node::Element] the component root
      # @param session [Capybara::Session, nil] defaults to the test's
      #   `page` (or Capybara.current_session)
      # @return [Tree]
      def poetry_tree(root, session: nil)
        Tree.new(root, session: session || testing_session)
      end

      # An Accordion tester rooted at the component.
      #
      # @param root [String, Capybara::Node::Element] the component root
      # @param session [Capybara::Session, nil] defaults to the test's
      #   `page` (or Capybara.current_session)
      # @return [Accordion]
      def poetry_accordion(root, session: nil)
        Accordion.new(root, session: session || testing_session)
      end

      # A DataTable tester rooted at the component.
      #
      # @param root [String, Capybara::Node::Element] the component root
      # @param session [Capybara::Session, nil] defaults to the test's
      #   `page` (or Capybara.current_session)
      # @return [DataTable]
      def poetry_data_table(root, session: nil)
        DataTable.new(root, session: session || testing_session)
      end

      # A ReorderableList tester rooted at the component.
      #
      # @param root [String, Capybara::Node::Element] the component root
      # @param session [Capybara::Session, nil] defaults to the test's
      #   `page` (or Capybara.current_session)
      # @return [ReorderableList]
      def poetry_reorderable_list(root, session: nil)
        ReorderableList.new(root, session: session || testing_session)
      end

      # Every poetry controller identifier on the current page that the
      # host's Stimulus application has NOT registered - empty when the
      # wiring is healthy. Stimulus never errors on an unknown identifier
      # (the element just stays inert), and one failed import in the
      # controllers graph silently takes every poetry controller with it,
      # so nothing else surfaces this.
      #
      # @param session [Capybara::Session, nil] defaults to the test's
      #   `page` (or Capybara.current_session)
      # @param application [String] JS expression naming the Stimulus
      #   application (Rails' default controllers/application.js exposes
      #   window.Stimulus)
      # @return [Array<String>] the unregistered identifiers, sorted
      # @raise [RegistrationError] when no application is reachable at all
      def poetry_unregistered_controllers(session: nil, application: "window.Stimulus")
        result = (session || testing_session).evaluate_script(Registration.script(application))
        raise RegistrationError, result["error"] if result["error"]

        result["missing"]
      end

      # Asserts that every poetry controller on the page is registered.
      # Flunks under Minitest, raises {RegistrationError} elsewhere, with
      # the identifiers and the two causes to check first.
      #
      # @param session [Capybara::Session, nil] defaults to the test's
      #   `page` (or Capybara.current_session)
      # @param application [String] JS expression naming the Stimulus
      #   application (default window.Stimulus)
      # @return [true]
      def assert_poetry_controllers_registered(session: nil, application: "window.Stimulus")
        result = (session || testing_session).evaluate_script(Registration.script(application))
        return true if !result["error"] && result["missing"].empty?

        message = Registration.message(result)
        respond_to?(:flunk, true) ? flunk(message) : raise(RegistrationError, message)
      end

      private

      # The Capybara session: the page when there is one.
      def testing_session
        respond_to?(:page) ? page : Capybara.current_session
      end
    end
  end
end
