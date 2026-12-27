# frozen_string_literal: true

require "test_helper"
require_relative "../tools/visual/axe"

# How a browser walk gives a page axe: once, by the browser's own command,
# and never without a word when axe did not load.
class VisualAxeTest < Minitest::Test
  SOURCE = "window.axe = { run() {} }"

  # A page as Visual::Axe reaches it through a session. It fails the test
  # that sends the source by execute_script, which reads all of it first.
  class Page
    attr_reader :sent

    def initialize(has_axe: false, answer: { "result" => { "type" => "object" } })
      @has_axe = has_axe
      @answer = answer
      @sent = []
    end

    def evaluate_script(_script) = @has_axe
    def driver = self
    def browser = self
    def page = self

    def command(method, **params)
      @sent << [method, params]
      @answer
    end
  end

  def setup
    @source = Visual::Axe.method(:source)
    Visual::Axe.define_singleton_method(:source) { SOURCE }
  end

  def teardown
    Visual::Axe.define_singleton_method(:source, @source)
  end

  def test_a_page_without_axe_is_sent_it_by_the_browsers_own_command
    page = Page.new
    Visual::Axe.give(page)

    assert_equal [["Runtime.evaluate", { expression: SOURCE }]], page.sent
  end

  def test_a_page_that_has_axe_is_sent_nothing
    page = Page.new(has_axe: true)
    Visual::Axe.give(page)

    assert_empty page.sent
  end

  def test_axe_that_does_not_load_stops_the_walk_and_says_why
    said = "SyntaxError: Unexpected token\n    at <anonymous>"
    page = Page.new(answer: { "exceptionDetails" => { "exception" => { "description" => said } } })
    error = assert_raises(Visual::Axe::Unloaded) { Visual::Axe.give(page) }

    assert_equal "axe did not load: SyntaxError: Unexpected token", error.message
  end

  def test_a_failure_with_no_words_still_stops_the_walk
    page = Page.new(answer: { "exceptionDetails" => {} })

    assert_raises(Visual::Axe::Unloaded) { Visual::Axe.give(page) }
  end
end
