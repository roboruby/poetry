require "test_helper"

# The operator register's line for each page (Poetry::Docs::OperatorRegister.pages),
# read directly: what an agent is told a page holds and how to work it.
# operator_register_test.rb under test/controllers serves the register.
class OperatorRegisterLinesTest < ActiveSupport::TestCase
  Register = Poetry::Docs::OperatorRegister
  EXAMPLES = "Each example sits in a Preview/Code tab pair - operate inside the Preview tab of the example you need.".freeze

  test "a block's line names the components it composes" do
    assert_equal "This page previews the Page header block, composing: breadcrumb, button, icon, separator. " \
                 "Operate the preview like a real screen.", Register.pages.fetch("/blocks/page-header")
  end

  test "a component's line claims the data-component the page stamps, underscores kept" do
    assert Register.pages.fetch("/components/date-field").start_with?("This page documents Date Field (data-component=date_field): keyboard-first")
    assert Register.pages.fetch("/components/date-field").end_with?(". #{EXAMPLES}")
  end

  test "a chart's and a guide's lines say how its examples sit" do
    assert_equal "This page documents the Line Chart (data-component=line_chart): server-rendered SVG - hover for tooltips; " \
                 "interactive demos are separate pages. #{EXAMPLES}", Register.pages.fetch("/charts/line")
    assert_equal "Installation guide. #{EXAMPLES}", Register.pages.fetch("/installation")
  end
end
