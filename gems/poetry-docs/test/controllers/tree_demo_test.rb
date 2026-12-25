# frozen_string_literal: true

require "test_helper"

# The Tree page's rows a person moves: its live tree, the demo endpoint
# that answers a move, and the tree with no JavaScript, where every
# button is a form the browser sends.
class TreeDemoTest < ActionDispatch::IntegrationTest
  PAGE = "/components/tree"
  FIRST = "documents.archive.notes_documents-report.budget.contract_archive-old.taxes"
  ROWS = %w[documents report budget contract archive old taxes notes].freeze
  STREAM = "text/vnd.turbo-stream.html, text/html, application/xhtml+xml"
  Demo = Poetry::Docs::TreeDemoController

  def tree(page) = page.at_css("#tree-demo")

  def rows_of(page) = tree(page).css('[data-slot="tree-item"]').pluck("data-value")

  def page_now = Nokogiri::HTML5(response.body)

  test "the page renders the live tree, every folder open and each row's form carrying the whole tree" do
    get PAGE

    assert_response :success
    live = tree(page_now)

    assert_equal ROWS, rows_of(page_now)
    assert_equal [ "Files", "" ], [ live["aria-label"], live["data-reorderable"] ]
    assert_equal %w[Documents Archive], live.css('[data-slot="tree-item"][aria-expanded="true"]').map { _1.at_css('[data-slot="tree-item-label"]').text }
    assert_empty live.css('[data-slot="tree-item"][hidden]')
    assert_equal [ "Weekly Report", "2" ], live.at_css("#tree-demo-item-report").then { [ _1.at_css('[data-slot="tree-item-label"]').text, _1["aria-level"] ] }
    live.css('[data-slot="tree-item"]').each do |row|
      form = row.at_css("form")

      assert_equal "/components/tree/items/#{row["data-value"]}?tree=#{FIRST}", form["action"]
      assert_equal "patch", form.at_css("input[name=_method]")["value"]
    end
    assert_select "h2#rows-a-person-moves", "Rows a person moves"
  end

  test "a move sent by Turbo is answered with one stream that morphs the tree into its new order" do
    patch "/components/tree/items/contract?tree=#{FIRST}", params: { position: '{"before":"report"}' },
                                                           headers: { "Accept" => STREAM }

    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert response.body.start_with?(%(<turbo-stream method="morph" action="replace" target="tree-demo"><template>))
    fragment = Nokogiri::HTML5.fragment(response.body[%r{<template>(.*)</template>}m, 1])
    moved = "documents.archive.notes_documents-contract.report.budget_archive-old.taxes"

    assert_equal %w[documents contract report budget archive old taxes notes], fragment.css('[data-slot="tree-item"]').pluck("data-value")
    assert_equal "/components/tree/items/budget?tree=#{moved}", fragment.at_css("#tree-demo-item-budget form")["action"]
  end

  test "with no JavaScript every button moves its row, and the page it lands on shows the new order" do
    get PAGE
    buttons = tree(page_now).css('[data-slot="tree-item"]').flat_map do |row|
      row.css("button[data-move]:not([disabled])").map { [ row["data-value"], row.at_css("form")["action"], _1["value"] ] }
    end

    assert_equal 10, buttons.size, "eight rows: three at the top, three under Documents and two under Archive, each less the Up of its first and the Down of its last"
    buttons.each do |key, action, value|
      patch action, params: { position: value }

      assert_response :see_other
      expected = Demo.move(Demo::FIRST, key, value)

      assert_equal "http://www.example.com/components/tree?tree=#{Demo.address(expected)}#tree-demo", response.location
      follow_redirect!

      assert_equal flat(expected), rows_of(page_now), "#{key} #{value}"
    end
  end

  test "a move puts a row among its own siblings and takes the rows under it along" do
    moved = Demo.move(Demo::FIRST, "documents", '{"after":"archive"}')

    assert_equal %w[archive documents notes], moved.fetch("")
    assert_equal %w[report budget contract], moved.fetch("documents")
    assert_equal %w[archive old taxes documents report budget contract notes], flat(moved)
    assert_equal({ "" => %w[documents archive notes], "documents" => %w[budget contract report], "archive" => %w[old taxes] },
                 Demo.move(Demo::FIRST, "report", "last"))
    assert_equal %w[taxes old], Demo.move(Demo::FIRST, "taxes", "first").fetch("archive")
  end

  test "a move it cannot make is refused with 422" do
    {
      "nothing it knows" => [ "budget", "middle" ],
      "not JSON" => [ "budget", "{before" ],
      "a row under another parent" => [ "budget", '{"after":"old"}' ],
      "its own parent" => [ "budget", '{"before":"documents"}' ],
      "beside itself" => [ "budget", '{"before":"budget"}' ],
      "a row that is not there" => [ "cake", "first" ]
    }.each do |why, (key, position)|
      patch "/components/tree/items/#{key}?tree=#{FIRST}", params: { position: position }, headers: { "Accept" => STREAM }

      assert_response :unprocessable_content, why
    end
  end

  test "a tree is carried in an address and read back from it" do
    assert_equal FIRST, Demo.address(Demo::FIRST)
    assert_equal Demo::FIRST, Demo.tree(FIRST)
    moved = "notes.documents.archive_documents-contract.report.budget_archive-taxes.old"

    assert_equal({ "" => %w[notes documents archive], "documents" => %w[contract report budget], "archive" => %w[taxes old] },
                 Demo.tree(moved))
    assert_equal moved, Demo.address(Demo.tree(moved))
  end

  test "an address that is not the demo's own rows under their own parents is the first visit's tree" do
    {
      "nothing" => nil, "a row twice" => FIRST.sub("budget", "report"), "a row missing" => FIRST.sub(".taxes", ""),
      "a row under another parent" => "documents.archive.notes_documents-report.budget_archive-old.taxes.contract",
      "a parent it does not have" => "#{FIRST}_notes-cake", "words" => "cake"
    }.each do |why, address|
      assert_equal Demo::FIRST, Demo.tree(address), why
    end
    get "#{PAGE}?tree=cake"

    assert_equal ROWS, rows_of(page_now)
    get "#{PAGE}?tree=notes.documents.archive_documents-contract.report.budget_archive-taxes.old"

    assert_equal %w[notes documents contract report budget archive taxes old], rows_of(page_now)
  end

  test "only a row's key is an address" do
    assert_raises(ActionController::RoutingError) do
      Rails.application.routes.recognize_path("/components/tree/items/Not-A-Key", method: :patch)
    end
    assert_equal({ controller: "poetry/docs/tree_demo", action: "update", id: "budget" },
                 Rails.application.routes.recognize_path("/components/tree/items/budget", method: :patch))
  end

  private

  # A tree's rows top to bottom, each parent's rows under it.
  def flat(tree, parent = "")
    tree.fetch(parent, []).flat_map { |key| [ key, *flat(tree, key) ] }
  end
end
