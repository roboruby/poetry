require "test_helper"

# How the docs relays read an assistant turn (Poetry::Docs::AgentActivity):
# the runs its parts group into, each part's Trace step, the tool call an
# MCP Apps activity answers, and a content part as an Attachment shows it.
# The relay pages render these; here each is read directly.
class AgentActivityTest < ActiveSupport::TestCase
  Activity = Poetry::Docs::AgentActivity
  Message = Struct.new(:id, :role, :parts)
  Transcript = Struct.new(:messages)

  test "adjacent text parts join, and a text part with nothing to say starts no run" do
    runs = Activity.runs([ { kind: :text, text: "  " }, { kind: :text, text: "Two " }, { kind: :text, text: "words" } ])

    assert_equal [ [ :text, "Two words" ] ], runs.map { |run| [ run.kind, run.text ] }
  end

  test "reasoning and tool parts share a run that text ends, and a call waiting on a person stands alone" do
    parts = [ { kind: :text, text: "Let me look." }, { kind: :reasoning, text: "Hm" }, { kind: :tool, name: "x", state: :done },
              { kind: :text, text: "So." }, { kind: :text, text: " Then." }, { kind: :tool, name: "y", state: :awaiting_approval },
              { kind: :tool, name: "z", state: :done }, { kind: :data, value: 1 } ]
    runs = Activity.runs(parts)

    assert_equal %i[text activity text approval activity part], runs.map(&:kind)
    assert_equal [ "Let me look.", "So. Then." ], runs.select { |run| run.kind == :text }.map(&:text)
    assert_equal [ %w[reasoning tool], %w[tool] ], runs.select { |run| run.kind == :activity }.map { |run| run.parts.map { |part| part[:kind].to_s } }
    assert_equal [ "y", 1 ], [ runs[3].part[:name], runs[5].part[:value] ]
  end

  test "reasoning reads Thinking, open, while it streams, and Thought, closed over its text, once it ends" do
    thinking = Activity.step({ kind: :reasoning, state: :streaming, text: "" })
    thought = Activity.step({ kind: :reasoning, state: :done, text: " Because. " })

    assert_equal [ "Thinking", :brain, :running, true, nil ], [ thinking.title, thinking.icon, thinking.status, thinking.open, thinking.detail ]
    assert_equal [ "Thought", nil, false, { kind: :reasoning, text: "Because." } ], [ thought.title, thought.status, thought.open, thought.detail ]
  end

  test "a tool call's state picks its words and its status" do
    call = { kind: :tool, name: "getWeather", input: { city: "Oslo" } }
    loading = Activity.step(call.merge(state: :loading))
    asking = Activity.step(call.merge(state: :awaiting_client, confirm: true))
    browser = Activity.step(call.merge(state: :awaiting_client))

    assert_equal [ "Getting the weather for Oslo", :sun, :running ], [ loading.title, loading.icon, loading.status ]
    assert_equal [ :pending, "waiting for you", "in the browser" ], [ asking.status, asking.description, browser.description ]
    assert_equal "Denied: Getting the weather for Oslo", Activity.step(call.merge(state: :denied)).title
  end

  test "a stopped run reads a call still waiting as stopped, and a finished call as finished" do
    call = { kind: :tool, name: "getWeather", input: {} }
    stopped = Activity.step(call.merge(state: :awaiting_client), stopped: true)

    assert_equal [ "Stopped: Getting the weather", :"circle-stop", "stopped" ], [ stopped.title, stopped.icon, stopped.description ]
    assert_equal "Got the weather", Activity.step(call.merge(state: :done, output: { monday: "sun" }), stopped: true).title
    assert_equal "Getting the weather", Activity.step(call.merge(state: :loading)).title
  end

  test "a finished call discloses its input, and its output in the tool's words, else as JSON" do
    plans = Activity.step({ kind: :tool, name: "lookup_plans", state: :done, input: { seats: 5 },
                            output: { plans: [ { name: "Team", seat_price: 12, min_seats: 5 }, { name: "Pro", seat_price: 20, min_seats: 1 } ] } })
    raw = Activity.step({ kind: :tool, name: "search", state: :done, output: { hits: 2 } })
    empty = Activity.step({ kind: :tool, name: "lookup_plans", state: :done })

    assert_equal [ "Looked up plans for 5 seats", { kind: :io, input: "{\"seats\":5}", output: "Team: $12 a seat, 5+ seats\nPro: $20 a seat, 1+ seats",
                                                     output_language: "text", media: [] } ], [ plans.title, plans.detail ]
    assert_equal [ "Ran search", { kind: :io, input: "{}", output: "{\"hits\":2}", output_language: "json", media: [] } ], [ raw.title, raw.detail ]
    assert_equal [ "Looked up plans", "null", "json" ], [ empty.title, empty.detail[:output], empty.detail[:output_language] ]
  end

  test "a result of content parts shows its text as the output and the rest as media" do
    image = { "type" => "image", "source" => { "type" => "url", "value" => "https://x.test/a.png" } }
    step = Activity.step({ kind: :tool, name: "draw", state: :done, input: { prompt: "a cat" },
                           result_content: [ { "type" => "text", "text" => "Here" }, "stray", image, { "type" => "text", "text" => "it is" } ] })

    assert_equal({ kind: :io, input: "{\"prompt\":\"a cat\"}", output: "Here\nit is", output_language: "text", media: [ image ] }, step.detail)
  end

  test "a failed call discloses its error: the error field, a text as it is, anything else as JSON" do
    failed = ->(output) { Activity.step({ kind: :tool, name: "bookDinner", state: :error, output: output }) }
    step = failed.call({ error: "No tables" })

    assert_equal [ "Couldn't book a table", :utensils, :error, { kind: :error, text: "No tables" } ], [ step.title, step.icon, step.status, step.detail ]
    assert_equal({ kind: :error, text: "an error in the kitchen" }, failed.call("an error in the kitchen").detail)
    assert_equal({ kind: :error, text: "{\"code\":503}" }, failed.call({ code: 503 }).detail)
  end

  test "each scripted tool says what it does with what its input names, and less when the input names less" do
    titles = ->(name, input) { Activity.tool(name, input).then { |tool| [ tool.running, tool.done, tool.failed ] } }

    assert_equal [ "Looking up plans", "Looked up plans", "Couldn't look up plans" ], titles.call("lookup_plans", {})
    assert_equal [ "Starting a 14-day Team trial", "Started a 14-day Team trial", "Couldn't start the 14-day Team trial" ],
                 titles.call("start_trial", { days: 14, plan: "Team" })
    assert_equal "Starting a Team trial", Activity.tool("start_trial", { plan: "Team" }).running
    assert_equal [ "Getting the weather", "Switching to a tab" ], [ Activity.tool("getWeather", nil).running, Activity.tool("poetry.sections.set_value", {}).running ]
    assert_equal [ "Running frobnicate", "Ran frobnicate", "Failed to run frobnicate" ], titles.call("frobnicate", { a: 1 })
  end

  test "a dinner booking names the venue and the day it has, and asks for the seats it was given or two" do
    booking = ->(input) { Activity.tool("bookDinner", input) }

    assert_equal [ "Booking the Ritz for Friday", "Denied booking the Ritz for Friday", "Book the Ritz for Friday?" ],
                 booking.call({ venue: "Ritz", day: "friday" }).then { |tool| [ tool.running, tool.denied, tool.ask ] }
    assert_equal [ "Booking for Friday", "Booking the Ritz", "Booking a table" ],
                 [ { day: "friday" }, { venue: "Ritz" }, {} ].map { |input| booking.call(input).running }
    assert_equal [ "A table for 4 under your name; a cancellation fee applies after 6pm.", "A table for 2 under your name; a cancellation fee applies after 6pm." ],
                 [ { seats: 4 }, {} ].map { |input| booking.call(input).ask_detail }
  end

  test "an approval asks in the tool's words, or asks whether to do what it would be doing" do
    assert_equal({ icon: :"panel-top", title: "Switch to the pricing tab?",
                   description: "The agent wants to change the tab on this page. It runs in your browser." },
                 Activity.approval({ kind: :tool, name: "poetry.sections.set_value", input: { value: "pricing" }, state: :awaiting_approval }))
    assert_equal({ icon: :search, title: "Looking up plans for 3 seats?", description: nil },
                 Activity.approval({ kind: :tool, name: "lookup_plans", input: { "seats" => 3 } }))
    assert_equal "Run frobnicate?", Activity.approval({ name: "frobnicate" })[:title]
  end

  test "each scripted tool reads its output in its own words, and as JSON when the output lacks them" do
    output = ->(name, out) { Activity.step({ kind: :tool, name: name, state: :done, output: out }).detail[:output] }

    assert_equal [ "Team, ends May 1", "{}" ], [ output.call("start_trial", { trial: "Team", ends: "May 1" }), output.call("start_trial", {}) ]
    assert_equal [ "Monday: sun\nTuesday: rain", "{}" ], [ output.call("getWeather", { monday: "sun", tuesday: "rain" }), output.call("getWeather", {}) ]
    assert_equal [ "R-12 at 19:00", "{\"seats\":2}" ], [ output.call("bookDinner", { confirmation: "R-12", time: "19:00" }), output.call("bookDinner", { seats: 2 }) ]
  end

  test "a subagent's step reads its state under its name, or as a subagent when it has none" do
    named = { name: "researcher" }
    running = Activity.subagent_step(named.merge(status: :running))
    stopped = Activity.subagent_step(named.merge(status: :running), stopped: true)
    paused = Activity.subagent_step(named.merge(status: :suspended))
    failed = Activity.subagent_step({ status: :error, error: { message: "out of budget" } })
    finished = Activity.subagent_step(named.merge(status: :finished, description: "3 sources"))

    assert_equal [ "Running the researcher subagent", :bot, :running, true ], [ running.title, running.icon, running.status, running.open ]
    assert_equal [ "Stopped the researcher subagent", :"circle-stop", "stopped", nil ], [ stopped.title, stopped.icon, stopped.description, stopped.status ]
    assert_equal [ "Paused the researcher subagent", :pending, "waiting for you" ], [ paused.title, paused.status, paused.description ]
    assert_equal [ "A subagent failed", :error, "out of budget" ], [ failed.title, failed.status, failed.description ]
    assert_equal [ "Ran the researcher subagent", "3 sources" ], [ finished.title, finished.description ]
    assert_equal [ "Delegated to a subagent", "Delegated to the scout subagent" ],
                 [ Activity.subagent_step(nil).title, Activity.subagent_step({ name: "scout", status: :new }).title ]
  end

  test "an MCP Apps activity answers the nearest earlier call with its input, past other roles and turns without calls" do
    asked, other = { kind: :tool, name: "lookup_plans", input: { seats: 5 } }, { kind: :tool, name: "start_trial", input: { days: 14 } }
    app = apps_message("m5", { "seats" => 5 }, { "days" => 14 })
    transcript = Transcript.new([ Message.new("m1", "assistant", [ { kind: :tool, name: "lookup_plans", input: { seats: 5 } } ]),
                                  Message.new("m2", "assistant", [ asked, other ]), Message.new("m3", "assistant", [ { kind: :text, text: "Here." } ]),
                                  Message.new("m4", "tool", [ { kind: :tool, name: "lookup_plans", input: { "seats" => 5 } } ]), app ])

    assert_same asked, Activity.app_tool(transcript, app)
  end

  test "an MCP Apps activity whose input no call shares answers that turn's last call" do
    first, last = { kind: :tool, name: "lookup_plans", input: { seats: 5 } }, { kind: :tool, name: "start_trial", input: { days: 14 } }
    app = apps_message("m2", { "seats" => 9 })
    bare = Message.new("m3", "activity", [])

    assert_same last, Activity.app_tool(Transcript.new([ Message.new("m1", "assistant", [ first, last ]), app ]), app)
    assert_same last, Activity.app_tool(Transcript.new([ Message.new("m1", "assistant", [ first, last ]), bare ]), bare)
  end

  test "an MCP Apps activity answers nothing outside a transcript, or with no call before it" do
    app = apps_message("m2", { "seats" => 5 })
    calls = Message.new("m1", "assistant", [ { kind: :tool, name: "lookup_plans", input: { seats: 5 } } ])

    assert_nil Activity.app_tool(nil, app)
    assert_nil Activity.app_tool(Transcript.new([ calls ]), app)
    assert_nil Activity.app_tool(Transcript.new([ Message.new("m1", "assistant", [ { kind: :text, text: "Hi" } ]), app ]), app)
  end

  test "an MCP Apps activity with no host shows the result's text under the tool's words, and names the app" do
    content = { "toolInput" => { "seats" => 5 }, "resourceUri" => "ui://shop/plans",
                "result" => { "content" => [ { "type" => "text", "text" => "Team: $12" } ] } }
    step = Activity.step({ kind: :activity, activity_type: "mcp-apps", content: content, tool_name: "lookup_plans" })

    assert_equal [ "Looked up plans for 5 seats", :"app-window", "app not shown", nil ], [ step.title, step.icon, step.description, step.status ]
    assert_equal [ :io, "{\"seats\":5}", "Team: $12", "text", [] ], step.detail.values_at(:kind, :input, :output, :output_language, :media)
    assert_includes step.detail[:note], "This tool has an app (ui://shop/plans)"
  end

  test "a failed MCP Apps activity reads as the tool failing, with the result's text or a stock line" do
    failed = ->(result, name = nil) { Activity.step({ kind: :activity, content: { "result" => result.merge("isError" => true) }, tool_name: name }) }
    told = failed.call({ "content" => [ { "type" => "text", "text" => "Out of stock" } ] }, "start_trial")
    silent = failed.call({})

    assert_equal [ "Couldn't start the trial", :"app-window", :error, "app not shown" ], [ told.title, told.icon, told.status, told.description ]
    assert_equal [ { kind: :error, text: "Out of stock" }, "Failed to run the app's tool", { kind: :error, text: "The tool failed." } ],
                 [ told.detail, silent.title, silent.detail ]
  end

  test "a data image opens in place, named by its type and format, and a data document downloads" do
    image = Activity.media({ "type" => "image", "source" => { "type" => "data", "mimeType" => "image/png", "value" => "AAA" } })
    document = Activity.media({ "type" => "document", "source" => { "type" => "data", "value" => "BBB" } })

    assert_equal [ :image, "data:image/png;base64,AAA", "Image PNG", "image/png", false, :"file-text" ], fields(image)
    assert_equal [ :file, "data:application/octet-stream;base64,BBB", "Document", "document", true, :"file-text" ], fields(document)
  end

  test "a linked part is named by its file name, else by the last segment of its address, and links without downloading" do
    photo = Activity.media({ "type" => "image", "source" => { "type" => "url", "value" => "https://x.test/a/photo.png?size=2#top" } })
    named = Activity.media({ "type" => "document", "metadata" => { "filename" => "Q3.pdf" },
                             "source" => { "type" => "url", "value" => "https://x.test/r/9", "mimeType" => "application/pdf" } })

    assert_equal [ :image, "https://x.test/a/photo.png?size=2#top", "photo.png", "image", false, :"file-text" ], fields(photo)
    assert_equal [ :file, "https://x.test/r/9", "Q3.pdf", "application/pdf", false, :"file-text" ], fields(named)
  end

  test "an image with nowhere to open is a file, and sound and video wear their own glyphs" do
    unlinked = Activity.media({ "type" => "image", "source" => { "type" => "url", "value" => "" } })
    sourceless = Activity.media({ "type" => "audio" })
    video = Activity.media({ "type" => "video", "source" => { "type" => "data", "mimeType" => "video/mp4", "value" => "CCC" } })

    assert_equal [ :file, nil, "Image", "image", false, :"file-text" ], fields(unlinked)
    assert_equal [ :file, nil, "Audio", "audio", false, :"file-music" ], fields(sourceless)
    assert_equal [ "Video MP4", true, :"file-video-camera" ], [ video.name, video.download, video.icon ]
  end

  private

  def fields(media) = [ media.kind, media.href, media.name, media.mime, media.download, media.icon ]

  # A message holding one MCP Apps activity per input, as the relay's transcript holds it.
  def apps_message(id, *inputs)
    Message.new(id, "activity", inputs.map { |input| { kind: :activity, activity_type: "mcp-apps", content: { "toolInput" => input } } })
  end
end
