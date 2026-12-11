require "test_helper"

# The A2UI demo's scripted agent (Poetry::Docs::A2uiShowcase.reply): what
# it sends back for each action a surface posts.
class A2uiShowcaseTest < ActiveSupport::TestCase
  Showcase = Poetry::Docs::A2uiShowcase

  test "signing in says whether the device is remembered" do
    assert_equal "This device is remembered.", note(reply("sign_in", "email" => "ada@example.test", "remember" => true))
    assert_equal "You will sign in again next time.", note(reply("sign_in", "email" => "ada@example.test", "remember" => false))
  end

  test "a chosen plan is kept and its button turned off" do
    button = reply("choose_plan", "plan" => "Team", "seats" => 10).last.dig("updateComponents", "components").sole

    assert_equal [ true, "Chosen: 10 seats" ], button.values_at("disabled", "text")
  end

  test "feedback is thanked with the first rating given, and an action it does not know gets nothing" do
    thanks = reply("send_feedback", "rating" => %w[good fine]).sole.dig("updateComponents", "components").last

    assert_equal "Thanks: noted as good.", thanks["text"]
    assert_empty reply("dance", {})
  end

  private

  def reply(name, context) = Showcase.reply({ "action" => { "name" => name, "context" => context } })

  def note(messages) = messages.sole.dig("updateComponents", "components").find { |component| component["id"] == "note" }["text"]
end
