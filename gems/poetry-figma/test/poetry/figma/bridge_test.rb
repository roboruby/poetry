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

  def test_files_never_leave_the_directory
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "plan.json"), "{}")
      subject = bridge(dir)

      assert_equal 200, subject.respond("GET", "/files/plan.json", "").first
      assert_equal 404, subject.respond("GET", "/files/../../etc/passwd", "").first
    end
  end
end
