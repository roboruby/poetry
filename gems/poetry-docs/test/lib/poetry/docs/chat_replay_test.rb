require "test_helper"

# The chat demo's replay (Poetry::Docs::ChatReplay): the segment an
# address asks for, kept inside the script.
class ChatReplayCursorTest < ActiveSupport::TestCase
  Replay = Poetry::Docs::ChatReplay

  test "the segment asked for is kept between the first and the script's last" do
    last = Replay.segments.length - 1

    assert_equal [ 1, 2, last, 1 ], [ {}, { s: "2" }, { s: "99" }, { s: "0" } ].map { |params| Replay.cursor(ActionController::Parameters.new(params)) }
  end
end
