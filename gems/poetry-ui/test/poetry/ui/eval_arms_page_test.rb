# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    # The page the eval's captures are taken from. The library's arm is
    # drawn as an installed app draws it, with both rules of the install's
    # base layer; the plain-Tailwind arm is drawn without the border rule,
    # which is the library's and not a plain app's.
    class EvalArmsPageTest < ActionDispatch::IntegrationTest
      BORDER_RULE = "border-color: var(--border)"

      def test_the_librarys_arm_is_drawn_with_the_install_base_layer_and_the_plain_arm_without_its_border_rule
        get "/eval/button/poetry"

        assert_response :success
        assert_includes response.body, BORDER_RULE

        get "/eval/button/raw_tailwind"

        assert_response :success
        refute_includes response.body, BORDER_RULE
        assert_includes response.body, "background-color: var(--background)", "the body rule it always had"
      end

      def test_a_preview_page_is_drawn_as_an_installed_app_draws_it
        get "/blocks/pricing"

        assert_response :success
        assert_includes response.body, BORDER_RULE
      end
    end
  end
end
