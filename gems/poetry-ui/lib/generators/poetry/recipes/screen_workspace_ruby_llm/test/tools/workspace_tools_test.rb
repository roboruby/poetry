# frozen_string_literal: true

require "test_helper"
require "turbo/broadcastable/test_helper"

# installed by the poetry `screen-workspace-ruby-llm` recipe. The tools the
# model composes screens with: what each stores, shows and answers.
class WorkspaceToolsTest < ActiveSupport::TestCase
  include Turbo::Broadcastable::TestHelper

  STAT = [{ id: "root", component: "Stat", label: "Late", value: "2" }].freeze

  setup do
    # The catalog in memory first, then one stored model: with none stored,
    # RubyLLM writes the whole catalog into the table for each test.
    RubyLLM.models.all
    RubyLLM::ActiveRecord::Model.find_or_create_by!(model_id: "stand-in", provider: "none") { |model| model.name = "Stand-in" }
    @chat = Chat.create!
  end

  test "a screen goes up, is redrawn where it is, and comes down" do
    streams = capture_turbo_stream_broadcasts(@chat) do
      assert_equal({ "ok" => true, "surfaces" => ["late"] }, render_late)
      assert UpdateSurfaceTool.new(@chat).execute(surface_id: "late", title: "Late today")["ok"]
      assert RemoveSurfaceTool.new(@chat).execute(surface_id: "late")["ok"]
    end

    assert_equal([%w[append workspace-surfaces], %w[replace tile-late], %w[remove tile-late]],
                 streams.map { |stream| [stream["action"], stream["target"]] })
    assert_equal "morph", streams[1]["method"]
    assert_includes streams[1].to_s, "Late today"
    assert_empty @chat.workspace.tiles
  end

  test "a screen that is refused is not stored or shown, and the model is told why" do
    streams = capture_turbo_stream_broadcasts(@chat) do
      answer = RenderSurfaceTool.new(@chat).execute(surface_id: "late", title: "Late",
                                                    components: [{ id: "root", component: "Stat", label: "Late" }])

      assert_equal({ "ok" => false, "errors" => ['Stat "root": value is required'] }, answer)
      refute RenderSurfaceTool.new(@chat).execute["ok"], "a call with nothing in it is answered, not raised"
      refute UpdateSurfaceTool.new(@chat).execute(surface_id: "gone", title: "X")["ok"]
    end

    assert_empty streams
    assert_equal 0, @chat.workspace_events.count
  end

  test "the orders tool answers with rows and the totals over them" do
    late = OrdersTool.new.execute(status: "late")

    assert_equal ["Late"], late[:rows].pluck(:status).uniq
    assert_equal(late[:count], late[:by_customer].sum { |group| group[:orders] })
    assert_in_delta(late[:total], late[:rows].sum { |row| row[:total] })
    assert_equal 2, OrdersTool.new.execute(customer: "lumen")[:count]
  end

  private

  def render_late
    RenderSurfaceTool.new(@chat).execute(surface_id: "late", title: "Late", components: STAT)
  end
end
