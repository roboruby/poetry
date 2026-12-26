# frozen_string_literal: true

require "test_helper"

# The Tree page's rows a person moves: its live tree, the demo endpoint
# that answers a move among siblings or to another parent, and the tree
# with no JavaScript, where every button is a form the browser sends.
class TreeDemoTest < ActionDispatch::IntegrationTest
  PAGE = "/components/tree"
  FIRST = "documents.archive.notes_documents-report.budget.contract_archive-old.taxes"
  ROWS = %w[documents report budget contract archive old taxes notes].freeze
  STREAM = "text/vnd.turbo-stream.html, text/html, application/xhtml+xml"
  Demo = Poetry::Docs::TreeDemoController

  def tree(page) = page.at_css("#tree-demo")

  def rows_of(page) = tree(page).css('[data-slot="tree-item"]').pluck("data-value")

  def page_now = Nokogiri::HTML5(response.body)

  def label_of(row) = row.at_css('[data-slot="tree-item-label"]').text

  test "the page renders the live tree, every folder open and each row's forms carrying the whole tree" do
    get PAGE

    assert_response :success
    live = tree(page_now)

    assert_equal ROWS, rows_of(page_now)
    assert_equal [ "Files", "" ], [ live["aria-label"], live["data-reorderable"] ]
    assert_equal %w[Documents Archive], live.css('[data-slot="tree-item"][aria-expanded="true"]').map { label_of(_1) }
    assert_empty live.css('[data-slot="tree-item"][hidden]')
    assert_equal [ "Weekly Report", "2" ], live.at_css("#tree-demo-item-report").then { [ label_of(_1), _1["aria-level"] ] }
    live.css('[data-slot="tree-item"]').each do |row|
      row.css("form").each do |form|
        assert_equal "/components/tree/items/#{row["data-value"]}?tree=#{FIRST}", form["action"]
        assert_equal "patch", form.at_css("input[name=_method]")["value"]
      end
    end
    assert_select "h2#rows-a-person-moves", "Rows a person moves"
  end

  # The page's recipe, block by block: each as the proof ran it, from its
  # first line to its last, with nothing before or after.
  RECIPE = {
    "# db/migrate/20261225000000_add_position_to_folders.rb" => [
      "Folder.heal_position_column!(name: :asc)", "add_index :folders, [:parent_id, :position], unique: true",
      "remove_column :folders, :position\n  end\nend"
    ],
    "# Gemfile" => [
      'gem "positioning"', "positioned on: :parent", "scope :roots, -> { where(parent_id: nil).order(:position, :id) }",
      "above = above.parent while above && above != self",
      "errors.add(:parent, \"can't be the folder itself or a folder inside it\") if above\n  end\nend"
    ],
    "# app/controllers/folders_controller.rb" => [
      "@folders = Current.user.folders.roots.includes(children: :children)",
      "parent = Current.user.folders.find(params[:parent_id]) if params[:parent_id].present?",
      "folder.update!(parent: parent, position: params.expect(:position))",
      "rescue Positioning::Error, ActiveRecord::RecordInvalid", "format.turbo_stream { head :unprocessable_content }",
      "alert: \"That folder can't go there.\", status: :see_other }\n    end\n  end\nend"
    ],
    "<%# app/views/folders/index.html.erb %>" => [
      '<%= poetry_tree(label: "Folders", id: "folders", reorderable: true) do |tree| %>',
      "<% builder.with_item(text: folder.name, value: folder.id, url: folder_path(folder)) do |node| %>",
      "<% under.call(tree, @folders) %>\n<% end %>"
    ],
    "# test/system/folders_test.rb" => [
      'folders = poetry_tree("#folders")', 'folders.move("Budget", :up, via: :keyboard)',
      'folders.drag("Report", onto: "Photos")', "assert_equal folders(:photos), folders(:report).reload.parent\n  end\nend"
    ]
  }.freeze

  test "the page prints the recipe as it was run, the four positions a move sends and the four keys" do
    get PAGE
    page = page_now
    blocks = page.css('[data-slot="code-block"] pre').map(&:text)

    RECIPE.each do |first, lines|
      block = blocks.find { |code| code.start_with?(first) }

      assert block, "no block opens with #{first}"
      lines.each { |line| assert_includes block, line }
      assert block.end_with?(lines.last), "#{first} ends with #{block[-40..].inspect}"
    end
    cells = page.css("td").map { _1.text.strip }

    assert_equal [ "first", "to the top of its new parent's rows", "last", "to the bottom of its new parent's rows",
                   '{"before":42}', "just before record 42, a row of its new parent",
                   '{"after":42}', "just after record 42, a row of its new parent" ],
                 cells[cells.index("first"), 8]
    assert_equal [ "Alt + Up", "before the sibling above it", "Alt + Down", "after the sibling below it",
                   "Alt + Shift + Right", "under the sibling above it, as its last (Indent)",
                   "Alt + Shift + Left", "after its parent, a level out (Outdent)" ],
                 cells[cells.index("Alt + Up"), 8]
    assert_equal [ "Alt + Up", "Alt + Down", "Alt + Shift + Right", "Alt + Shift + Left" ], page.css("td kbd").map(&:text)
  end

  test "a move sent by Turbo is answered with one stream that morphs the tree into its new order" do
    patch "/components/tree/items/contract?tree=#{FIRST}",
          params: { position: '{"before":"report"}', parent_id: "documents" }, headers: { "Accept" => STREAM }

    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert response.body.start_with?(%(<turbo-stream method="morph" action="replace" target="tree-demo"><template>))
    fragment = Nokogiri::HTML5.fragment(response.body[%r{<template>(.*)</template>}m, 1])
    moved = "documents.archive.notes_documents-contract.report.budget_archive-old.taxes"

    assert_equal %w[documents contract report budget archive old taxes notes],
                 fragment.css('[data-slot="tree-item"]').pluck("data-value")
    assert_equal "/components/tree/items/budget?tree=#{moved}", fragment.at_css("#tree-demo-item-budget form")["action"]
  end

  test "with no JavaScript every button moves its row, and the page it lands on shows the tree it promised" do
    get PAGE
    buttons = tree(page_now).css('[data-slot="tree-item"]').flat_map do |row|
      row.css("button[data-move]:not([disabled])").map do |button|
        form = button.ancestors("form").first
        [ row["data-value"], form["action"], button["value"], form.at_css('[data-slot="tree-item-parent"]')["value"] ]
      end
    end

    assert_equal 20, buttons.size, "five Ups, five Downs, five Outdents and five Indents"
    buttons.each do |key, action, position, parent|
      patch action, params: { position: position, parent_id: parent }

      assert_response :see_other
      expected = Demo.move(Demo::FIRST, key, position, parent)

      assert_equal "http://www.example.com/components/tree?tree=#{Demo.address(expected)}#tree-demo", response.location
      follow_redirect!

      assert_equal Demo.rows(expected), rows_of(page_now), "#{key} #{position} under #{parent.inspect}"
      assert_equal ROWS.sort, rows_of(page_now).sort
    end
  end

  test "a move among siblings names the parent the row has, and takes the rows under it along" do
    moved = Demo.move(Demo::FIRST, "documents", '{"after":"archive"}', "")

    assert_equal %w[archive documents notes], moved.fetch("")
    assert_equal %w[report budget contract], moved.fetch("documents")
    assert_equal %w[archive old taxes documents report budget contract notes], Demo.rows(moved)
    assert_equal({ "" => %w[documents archive notes], "documents" => %w[budget contract report], "archive" => %w[old taxes] },
                 Demo.move(Demo::FIRST, "report", "last", "documents"))
    assert_equal %w[taxes old], Demo.move(Demo::FIRST, "taxes", "first", "archive").fetch("archive")
  end

  test "a move to another parent takes the row out of the one it had and puts it among the new one's rows" do
    into = Demo.move(Demo::FIRST, "budget", '{"after":"old"}', "archive")

    assert_equal({ "" => %w[documents archive notes], "documents" => %w[report contract], "archive" => %w[old budget taxes] }, into)
    out = Demo.move(Demo::FIRST, "taxes", '{"before":"documents"}', nil)

    assert_equal({ "" => %w[taxes documents archive notes], "documents" => %w[report budget contract], "archive" => %w[old] }, out)
    assert_equal %w[documents archive notes report], Demo.move(Demo::FIRST, "report", "last", "").fetch("")
  end

  test "a row goes under a row that had none, and a parent left with none is a row with none again" do
    under = Demo.move(Demo::FIRST, "taxes", "last", "notes")

    assert_equal({ "" => %w[documents archive notes], "documents" => %w[report budget contract], "archive" => %w[old],
                   "notes" => %w[taxes] }, under)
    emptied = Demo.move(under, "old", "first", "notes")

    assert_equal({ "" => %w[documents archive notes], "documents" => %w[report budget contract], "notes" => %w[old taxes] },
                 emptied)
    assert_equal "documents.archive.notes_documents-report.budget.contract_notes-old.taxes", Demo.address(emptied)
    assert_equal emptied, Demo.tree(Demo.address(emptied))
    assert_equal %w[documents report budget contract archive notes old taxes], Demo.rows(emptied)
  end

  test "a whole folder moves under another with everything in it" do
    moved = Demo.move(Demo::FIRST, "archive", "last", "documents")

    assert_equal %w[documents report budget contract archive old taxes notes], Demo.rows(moved)
    assert_equal [ %w[documents notes], %w[report budget contract archive], %w[old taxes] ],
                 moved.values_at("", "documents", "archive")
  end

  test "a move it cannot make is refused with 422" do
    {
      "nothing it knows" => [ "budget", "middle", "documents" ],
      "not JSON" => [ "budget", "{before", "documents" ],
      "a sibling that is under another parent" => [ "budget", '{"after":"old"}', "documents" ],
      "a sibling that is not under the parent named" => [ "budget", '{"after":"report"}', "archive" ],
      "beside itself" => [ "budget", '{"before":"budget"}', "documents" ],
      "a row that is not there" => [ "cake", "first", "" ],
      "a parent that is not there" => [ "budget", "last", "cake" ],
      "under itself" => [ "documents", "last", "documents" ],
      "under a row of its own" => [ "documents", "last", "budget" ]
    }.each do |why, (key, position, parent)|
      patch "/components/tree/items/#{key}?tree=#{FIRST}", params: { position: position, parent_id: parent },
                                                           headers: { "Accept" => STREAM }

      assert_response :unprocessable_content, why
    end
  end

  test "a row is never moved under a row that stands under it, however deep" do
    nested = Demo.move(Demo.move(Demo::FIRST, "archive", "last", "documents"), "notes", "last", "taxes")

    assert_equal %w[documents report budget contract archive old taxes notes], Demo.rows(nested)
    assert_nil Demo.move(nested, "documents", "last", "notes")
    assert_nil Demo.move(nested, "archive", "first", "taxes")
    assert_equal %w[archive old taxes notes documents report budget contract],
                 Demo.rows(Demo.move(nested, "archive", '{"before":"documents"}', ""))
  end

  test "a tree is carried in an address and read back from it" do
    assert_equal FIRST, Demo.address(Demo::FIRST)
    assert_equal Demo::FIRST, Demo.tree(FIRST)
    moved = "notes.documents_documents-contract.archive_archive-taxes.old.report_report-budget"

    assert_equal({ "" => %w[notes documents], "documents" => %w[contract archive], "archive" => %w[taxes old report],
                   "report" => %w[budget] }, Demo.tree(moved))
    assert_equal moved, Demo.address(Demo.tree(moved))
  end

  test "an address that is not the demo's own rows, each once and each reached from the top, is the first visit's tree" do
    {
      "nothing" => nil, "a row twice" => FIRST.sub("budget", "report"), "a row missing" => FIRST.sub(".taxes", ""),
      "a row it does not have" => "#{FIRST}_notes-cake", "words" => "cake",
      "a parent it does not have" => "documents.archive.notes_documents-report.budget.contract_cake-old.taxes",
      "two rows under each other" => "documents.archive.notes_documents-report.budget.contract_old-taxes_taxes-old",
      "a row under itself" => "documents.archive.notes_documents-report.budget.contract_archive-old_taxes-taxes"
    }.each do |why, address|
      assert_equal Demo::FIRST, Demo.tree(address), why
    end
    get "#{PAGE}?tree=cake"

    assert_equal ROWS, rows_of(page_now)
    get "#{PAGE}?tree=notes.documents_documents-contract.archive_archive-taxes.old.report_report-budget"

    assert_equal %w[notes documents contract archive taxes old report budget], rows_of(page_now)
    assert_equal "4", tree(page_now).at_css("#tree-demo-item-budget")["aria-level"]
  end

  test "only a row's key is an address" do
    assert_raises(ActionController::RoutingError) do
      Rails.application.routes.recognize_path("/components/tree/items/Not-A-Key", method: :patch)
    end
    assert_equal({ controller: "poetry/docs/tree_demo", action: "update", id: "budget" },
                 Rails.application.routes.recognize_path("/components/tree/items/budget", method: :patch))
  end
end
