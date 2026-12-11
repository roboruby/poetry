require "test_helper"

# The relay page's edge states (Poetry::Docs::AguiStates): each one a
# transcript fed through the strict pipeline, read here for what its row
# shows.
class AguiStatesTest < ActiveSupport::TestCase
  States = Poetry::Docs::AguiStates

  test "each state is a transcript of the turn it names, in the page's order" do
    shown = States.all.to_h do |state|
      [ state.id, state.transcript.messages.map { |message| [ message.id, message.parts.map { |part| [ part[:kind], part[:state] ].compact } ] } ]
    end

    assert_equal({ "attachments" => [ [ "s1-u", [ %i[text done], [ :media ], [ :media ] ] ], [ "s1-a", [ %i[text done] ] ] ],
                   "tool-parts" => [ [ "s2-a", [ %i[tool done] ] ] ],
                   "declined" => [ [ "s3-a", [ %i[tool denied] ] ] ],
                   "failed-subagent" => [ [ "s4-sub-a", [ %i[tool loading] ] ], [ "s4-a", [ %i[text done] ] ] ],
                   "cancelled" => [ [ "s5-a", [ %i[tool loading] ] ] ],
                   "truncated" => [ [ "s6-a", [ %i[text done] ] ] ] }, shown)
  end

  test "the reply to the attachments is the agent's whole sentence" do
    assert_equal "Ten seats on the chart: the Team plan fits.", state("attachments").transcript.messages.last.parts.sole[:text]
  end

  test "the declined call was one that asks first" do
    assert_equal [ :denied, true ], state("declined").transcript.messages.sole.parts.sole.values_at(:state, :confirm)
  end

  private

  def state(id) = States.all.find { |state| state.id == id }
end
