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
