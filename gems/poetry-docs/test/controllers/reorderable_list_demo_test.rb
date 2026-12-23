# frozen_string_literal: true

require "test_helper"

# The Reorderable List page: its two live lists, the demo endpoint that
# answers their moves, and the list with no JavaScript, where every button
# is a form the browser sends.
class ReorderableListDemoTest < ActionDispatch::IntegrationTest
  PAGE = "/components/reorderable-list"
  CHECKLIST = %w[announce demo docs newsletter release].freeze
  STREAM = "text/vnd.turbo-stream.html, text/html, application/xhtml+xml"

  def list(page, name) = page.at_css("#reorderable-list-#{name}")

  def order_of(page, name) = list(page, name).css("li").pluck("data-key")

  def page_now = Nokogiri::HTML5(response.body)

  test "the page renders both live lists, each row's form carrying the order, and the read-only one with none" do
    get PAGE

    assert_response :success
    page = page_now

    assert_equal CHECKLIST, order_of(page, "checklist")
    assert_equal %w[copy screens review launch], order_of(page, "tasks")
    list(page, "checklist").css("li").each do |row|
      form = row.at_css("form")

      assert_equal "/components/reorderable-list/checklist/items/#{row["data-key"]}?order=#{CHECKLIST.join(".")}",
                   form["action"]
      assert_equal "patch", form.at_css("input[name=_method]")["value"]
    end
    read_only = page.css("[data-slot=reorderable-list]").reject { _1["data-controller"] }.sole

    assert_empty read_only.css("form, button")
    assert_select "h2#sortable-lists", "Sortable lists"
  end

  test "a move sent by Turbo is answered with one stream that replaces the list in its new order" do
    patch "/components/reorderable-list/checklist/items/docs?order=#{CHECKLIST.join(".")}",
          params: { position: '{"before":"announce"}' }, headers: { "Accept" => STREAM }

    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert response.body.start_with?(%(<turbo-stream action="replace" target="reorderable-list-checklist"><template>))
    fragment = Nokogiri::HTML5.fragment(response.body[%r{<template>(.*)</template>}m, 1])
    moved = %w[docs announce demo newsletter release]

    assert_equal moved, fragment.css("li").pluck("data-key")
    assert_equal "/components/reorderable-list/checklist/items/demo?order=#{moved.join(".")}",
                 fragment.at_css("#reorderable-list-item-demo form")["action"]
  end

  test "with no JavaScript every button moves its row, and the page it lands on shows the new order" do
    get PAGE
    buttons = list(page_now, "checklist").css("li").flat_map do |row|
      row.css("button:not([disabled])").map { [ row["data-key"], row.at_css("form")["action"], _1["value"] ] }
    end

    assert_equal 16, buttons.size, "five rows of four buttons, less Top and Up on the first and Down and Bottom on the last"
    buttons.each do |key, action, value|
      patch action, params: { position: value }

      assert_response :see_other
      follow_redirect!
      expected = Poetry::Docs::ReorderableListDemoController.move(CHECKLIST, key, value)

      assert_equal expected, order_of(page_now, "checklist"), "#{key} #{value}"
      assert_equal CHECKLIST.size, expected.uniq.size
    end
  end

  test "a move is read as the positioning gem reads it" do
    move = ->(key, position) { Poetry::Docs::ReorderableListDemoController.move(%w[a b c d], key, position) }

    assert_equal %w[c a b d], move.call("c", "first")
    assert_equal %w[a c d b], move.call("b", "last")
    assert_equal %w[a d b c], move.call("d", '{"before":"b"}')
    assert_equal %w[b c a d], move.call("a", '{"after":"c"}')
    assert_equal %w[a b c d], move.call("d", '{"after":"c"}'), "a move to where it is stays"
  end

  test "a move it cannot make is refused with 422" do
    order = "?order=#{CHECKLIST.join(".")}"
    {
      "nothing it knows" => [ "docs", "middle" ],
      "not JSON" => [ "docs", "{before" ],
      "two keys" => [ "docs", '{"before":"demo","after":"demo"}' ],
      "a row of no list" => [ "docs", '{"after":"cake"}' ],
      "beside itself" => [ "docs", '{"before":"docs"}' ],
      "a row that is not there" => [ "cake", "first" ]
    }.each do |why, (key, position)|
      patch "/components/reorderable-list/checklist/items/#{key}#{order}", params: { position: position },
                                                                           headers: { "Accept" => STREAM }

      assert_response :unprocessable_content, why
    end
  end

  test "an order that is not the list's own rows each once is the first visit's order" do
    get "#{PAGE}?checklist=docs.docs.demo"

    assert_equal CHECKLIST, order_of(page_now, "checklist")
    get "#{PAGE}?checklist=release.newsletter.docs.demo.announce"

    assert_equal %w[release newsletter docs demo announce], order_of(page_now, "checklist")
    assert_equal %w[copy screens review launch], order_of(page_now, "tasks"), "one list's order leaves the other alone"
  end

  test "only the two lists are addresses" do
    assert_raises(ActionController::RoutingError) do
      Rails.application.routes.recognize_path("/components/reorderable-list/other/items/docs", method: :patch)
    end
  end
end
