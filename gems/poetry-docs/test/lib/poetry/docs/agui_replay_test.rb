require "test_helper"

# The AG-UI replay the docs relay plays (Poetry::Docs::AguiReplay): four
# runs of events, the transcript a page rebuilds from the runs before its
# own, and the A2UI surfaces that transcript painted.
class AguiReplayTest < ActiveSupport::TestCase
  Replay = Poetry::Docs::AguiReplay

  test "a run streams its reasoning, then its text, in deltas of three words" do
    run = Replay.events(1)
    reasoning = run.select { |event| event["type"] == "REASONING_MESSAGE_CONTENT" }.map { |event| event["delta"] }

    assert_equal %w[RUN_STARTED REASONING_MESSAGE_START REASONING_MESSAGE_CONTENT], run.first(3).map { |event| event["type"] }
    assert_equal "The team size ", reasoning.first
    assert_equal "The team size points at the Team plan; the plans tool has the current numbers.", reasoning.join
    assert_equal "REASONING_MESSAGE_END", run[reasoning.size + 2]["type"]
  end

  # The table fragment under _meta is rendered afresh, with new tab ids.
  test "the plans app's result replaces the activity it is sent as, the same plans every run" do
    snapshot = Replay.events(1).find { |event| event["type"] == "ACTIVITY_SNAPSHOT" }

    assert snapshot["replace"]
    assert_equal Replay.plans_app_result.except("_meta"), snapshot.dig("content", "result").except("_meta")
    assert_equal false, Replay.plans_app_result["isError"]
    assert_equal "pro", Replay.plans_app_result.dig("structuredContent", "recommended"), "Pro seats ten"
  end

  test "the reminder names the email the surface posted, or the person when it posted none" do
    assert_equal "Reminder set for ", deltas(Replay.events(4)).first
    assert deltas(Replay.events(4)).join.start_with?("Reminder set for you, three days before the trial ends.")
    assert deltas(Replay.events(4, email: "")).join.start_with?("Reminder set for you, ")
    assert deltas(Replay.events(4, email: "ada@example.test")).join.start_with?("Reminder set for ada@example.test, three days")
  end

  test "the trial surface sends its data model with its action" do
    assert_equal [ "trial", true ], Replay.trial_surface.first.fetch("createSurface").values_at("surfaceId", "sendDataModel")
  end

  test "the page advertises the tabs' tool to the agent" do
    tools = Replay.client_tools

    assert_equal [ Replay::CLIENT_TOOL ], tools.map { |tool| tool["name"] }
    assert_equal [ "value" ], tools.first.dig("parameters", "required")
  end

  test "the transcript before a run holds the person's message and every earlier run, the tab tool answered once" do
    assert_equal %w[u1 m1-thinking m1 t-plans c-tab-result m2 m3-billing t-trial m3],
                 Replay.transcript_before(4, decision: true).messages_for_input.map { |message| message["id"] }
    assert_equal [ %w[u1 user] ], Replay.transcript_before(1).messages.map { |message| [ message.id, message.role ] }
  end

  test "the tab tool is answered with the browser's result, a default one, or declined" do
    chosen = '{"value":"plans","changed":true}'

    assert_equal '{"value":"pricing","changed":true}', tab_answer(Replay.transcript_before(2))
    assert_equal chosen, tab_answer(Replay.transcript_before(2, tool_result: chosen))
    assert_equal :denied, tab_part(Replay.transcript_before(2, tool_result: Replay::DECLINED))[:state]
  end

  test "the surfaces are the ones the a2ui-surface activities painted, and no other activity's" do
    elsewhere = Poetry::Agent::AGUI::Transcript.new
    elsewhere.apply({ "type" => "ACTIVITY_SNAPSHOT", "messageId" => "x1", "activityType" => "elsewhere",
                      "content" => { "a2ui_operations" => Replay.trial_surface } })

    assert_equal [ "trial" ], Replay.surface_session(Replay.transcript_before(4, decision: true)).surfaces.keys
    assert_empty Replay.surface_session(Replay.transcript_before(3, decision: true)).surfaces
    assert_equal [ "elsewhere" ], elsewhere.messages.flat_map(&:parts).map { |part| part[:activity_type] }
    assert_empty Replay.surface_session(elsewhere).surfaces
  end

  private

  def deltas(events) = events.select { |event| event["type"] == "TEXT_MESSAGE_CONTENT" }.map { |event| event["delta"] }

  def tab_part(transcript) = transcript.messages.flat_map(&:parts).find { |part| part[:tool_call_id] == "c-tab" }

  def tab_answer(transcript) = transcript.messages_for_input.find { |message| message["toolCallId"] == "c-tab" }&.fetch("content")
end
