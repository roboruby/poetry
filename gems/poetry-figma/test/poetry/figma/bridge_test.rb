# frozen_string_literal: true

require "test_helper"
require "tmpdir"

class BridgeTest < Minitest::Test
  def bridge(dir = Dir.pwd)
    Poetry::Figma::Bridge.new(port: 0, dir: dir, log: nil)
  end

  def test_health_and_preflight
    subject = bridge

    assert_equal 204, subject.respond("OPTIONS", "/poll", "").first
    status, _, body = subject.respond("GET", "/health", "")

    assert_equal [200, true], [status, JSON.parse(body)["ok"]]
  end

  # The designer's panel lists what it can take from the bridge (Matt's "Designer's way in", 2026-12-12): the
  # libraries an app pushed and the screens it captured, then fetches one, a screen's by its folder.
  def test_the_panel_lists_the_plans_it_can_take
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "screens/orders-1440"))
      File.write(File.join(dir, "robosite-light.plan.json"), "{}")
      File.write(File.join(dir, "robosite-light.sources.json"), "{}")
      File.write(File.join(dir, "screens/orders-1440/plan.json"), %({"screens":[]}))
      subject = bridge(dir)
      _, _, body = subject.respond("GET", "/plans", "")

      assert_equal({ "ok" => true, "plans" => ["robosite-light.plan.json"],
                     "screens" => ["screens/orders-1440/plan.json"] }, JSON.parse(body))
      assert_equal %({"screens":[]}), subject.respond("GET", "/files/screens/orders-1440/plan.json", "").last
      assert_equal 404, subject.respond("GET", "/files/../outside.json", "").first
    end
  end

  def test_a_command_waits_for_the_plugins_result
    subject = bridge
    caller = Thread.new { subject.respond("POST", "/command", JSON.generate("op" => "status", "wait" => 5)) }
    command = nil
    10.times do
      status, _, body = subject.respond("GET", "/poll", "")
      command = JSON.parse(body) if status == 200
      break if command
    end

    assert_equal "status", command["op"]
    subject.respond("POST", "/result/#{command["id"]}", JSON.generate("ok" => true, "file" => "Untitled"))
    status, _, body = caller.value

    assert_equal [200, "Untitled"], [status, JSON.parse(body)["file"]]
  end

  def test_a_command_given_up_on_never_reaches_a_plugin
    subject = Poetry::Figma::Bridge.new(port: 0, dir: Dir.pwd, log: nil, poll_wait: 0.2)
    status, = subject.respond("POST", "/command", JSON.generate("op" => "eval", "wait" => 0.1))

    assert_equal 504, status
    # A plugin opening later (in another file) is handed nothing.
    assert_equal 204, subject.respond("GET", "/poll", "").first

    # A command still waited on is handed over as before.
    caller = Thread.new { subject.respond("POST", "/command", JSON.generate("op" => "status", "wait" => 5)) }
    command = nil
    20.times do
      status, _, body = subject.respond("GET", "/poll", "")
      command = JSON.parse(body) if status == 200
      break if command
    end
    subject.respond("POST", "/result/#{command["id"]}", JSON.generate("ok" => true))

    assert_equal 200, caller.value.first
  end

  def poll(subject, file, plugin)
    status, _, body = subject.respond("GET", "/poll?#{URI.encode_www_form("file" => file, "plugin" => plugin)}", "")
    reply = status == 200 ? JSON.parse(body) : {}
    reply["op"] ? reply : nil
  end

  def test_a_command_naming_a_file_goes_to_that_files_plugin
    subject = Poetry::Figma::Bridge.new(port: 0, dir: Dir.pwd, log: nil, poll_wait: 0.05)
    poll(subject, "vega·light", "a")
    poll(subject, "nova·dark", "b")
    caller = Thread.new do
      subject.respond("POST", "/command", JSON.generate("op" => "status", "file" => "nova·dark", "wait" => 5))
    end
    command = nil
    40.times do
      assert_nil poll(subject, "vega·light", "a")
      command = poll(subject, "nova·dark", "b")
      break if command
    end

    assert_equal "status", command["op"]
    subject.respond("POST", "/result/#{command["id"]}", JSON.generate("ok" => true, "file" => "nova"))

    assert_equal [200, "nova"], [caller.value.first, JSON.parse(caller.value.last)["file"]]
  end

  def test_while_a_file_has_work_the_others_polls_give_up_their_connection
    subject = Poetry::Figma::Bridge.new(port: 0, dir: Dir.pwd, log: nil, poll_wait: 3)
    poll(subject, "vega·light", "a")
    # Waiting at the bridge with nothing to do, it holds one of Figma's six connections.
    idle = Thread.new { subject.respond("GET", "/poll?file=vega%C2%B7light&plugin=a", "") }
    sleep 0.2
    caller = Thread.new do
      subject.respond("POST", "/command", JSON.generate("op" => "status", "file" => "nova·dark", "wait" => 5))
    end
    started = Time.now
    status, _, body = idle.value

    assert_equal [200, { "wait" => Poetry::Figma::Bridge::BACK_OFF }], [status, JSON.parse(body)]
    assert_operator Time.now - started, :<, 1
    command = poll(subject, "nova·dark", "b")
    subject.respond("POST", "/result/#{command["id"]}", JSON.generate("ok" => true))

    assert_equal 200, caller.value.first
    # The file with work keeps its poll waiting.
    held = Time.now
    poll_wait = Thread.new { subject.respond("GET", "/poll?file=nova%C2%B7dark&plugin=b", "") }

    assert_equal 204, poll_wait.value.first
    assert_operator Time.now - held, :>, 2
  end

  def test_a_command_naming_no_file_is_refused_while_two_files_are_open
    subject = Poetry::Figma::Bridge.new(port: 0, dir: Dir.pwd, log: nil, poll_wait: 0.05)
    poll(subject, "vega·light", "a")
    poll(subject, "", "b")
    status, _, body = subject.respond("POST", "/command", JSON.generate("op" => "status", "wait" => 1))

    assert_equal 409, status
    assert_includes JSON.parse(body)["error"], "2 files (a file with no library, vega·light)"
    files = JSON.parse(subject.respond("GET", "/health", "").last)["files"]

    assert_equal([["", true], ["vega·light", true]], files.map { [it["file"], it["open"]] })
  end

  def test_with_one_file_open_a_command_naming_none_goes_to_it
    subject = Poetry::Figma::Bridge.new(port: 0, dir: Dir.pwd, log: nil, poll_wait: 0.05)
    poll(subject, "vega·light", "a")
    caller = Thread.new { subject.respond("POST", "/command", JSON.generate("op" => "status", "wait" => 5)) }
    command = nil
    40.times { break if (command = poll(subject, "vega·light", "a")) }
    subject.respond("POST", "/result/#{command["id"]}", JSON.generate("ok" => true))

    assert_equal 200, caller.value.first
  end

  def test_a_command_for_the_file_with_no_library_waits_for_that_files_plugin
    subject = Poetry::Figma::Bridge.new(port: 0, dir: Dir.pwd, log: nil, poll_wait: 0.05)
    poll(subject, "vega·light", "a")
    poll(subject, "", "new")
    caller = Thread.new do
      subject.respond("POST", "/command", JSON.generate("op" => "apply", "file" => "", "wait" => 5))
    end
    command = nil
    40.times do
      assert_nil poll(subject, "vega·light", "a")
      break if (command = poll(subject, "", "new"))
    end
    subject.respond("POST", "/result/#{command["id"]}", JSON.generate("ok" => true))

    assert_equal ["apply", 200], [command["op"], caller.value.first]
  end

  def test_a_plugin_opened_again_in_its_file_ends_the_closed_ones_poll
    subject = Poetry::Figma::Bridge.new(port: 0, dir: Dir.pwd, log: nil, poll_wait: 3)
    old = Thread.new { poll(subject, "vega·light", "old") }
    sleep 0.2
    started = Time.now
    fresh = Thread.new { poll(subject, "vega·light", "new") }

    assert_nil old.value
    assert_operator Time.now - started, :<, 1
    caller = Thread.new do
      subject.respond("POST", "/command", JSON.generate("op" => "status", "file" => "vega·light", "wait" => 5))
    end
    command = fresh.value || poll(subject, "vega·light", "new")
    subject.respond("POST", "/result/#{command["id"]}", JSON.generate("ok" => true))

    assert_equal 200, caller.value.first
    files = JSON.parse(subject.respond("GET", "/health", "").last)["files"]

    assert_equal(["vega·light"], files.map { it["file"] })
  end

  def test_saves_a_review_the_plugin_sends
    Dir.mktmpdir do |dir|
      subject = bridge(dir)
      status, _, body = subject.respond("POST", "/review",
                                        JSON.generate("kind" => "poetry-figma-review", "tokens" => {}))
      saved = JSON.parse(body)

      assert_equal 200, status
      assert_match(/figma-review-\d{8}-\d{6}\.json\z/, saved["path"])
      assert_equal "poetry-figma-review", JSON.parse(File.read(File.join(dir, File.basename(saved["path"]))))["kind"]
      assert_equal 422, subject.respond("POST", "/review", JSON.generate("op" => "status")).first
    end
  end

  def test_files_never_leave_the_directory
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "plan.json"), "{}")
      subject = bridge(dir)

      assert_equal 200, subject.respond("GET", "/files/plan.json", "").first
      assert_equal 404, subject.respond("GET", "/files/../../etc/passwd", "").first
    end
  end
end
