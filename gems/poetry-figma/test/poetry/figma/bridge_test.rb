# frozen_string_literal: true

require "test_helper"
require "stringio"
require "tmpdir"

# The bridge between an agent and the Figma plugin: its routes, the plugins it sees polling, the commands it
# hands them and the results it carries back, and the HTTP it serves them over on the loopback. Every wait is
# bounded: a bridge that waits forever is the bug, so a test does not wait with it.
class BridgeTest < Minitest::Test
  Bridge = Poetry::Figma::Bridge

  # A bridge that keeps the sockets run opened, so a test can reach them over TCP and close them.
  class Served < Poetry::Figma::Bridge
    attr_reader :servers

    def listen
      @servers = super
    end
  end

  def bridge(dir = Dir.pwd, poll_wait: 0.05, log: nil)
    Bridge.new(port: 0, dir: dir, log: log, poll_wait: poll_wait)
  end

  def later(&)
    Thread.new(&).tap { |thread| thread.report_on_exception = false }
  end

  # The block's value, from a thread given +seconds+ to finish.
  def within(seconds = 2, &)
    thread = later(&)
    finished = thread.join(seconds)
    thread.kill unless finished

    assert finished, "still waiting after #{seconds}s"
    thread.value
  end

  # Time as the bridge reads it, moved by the test: the real clock +ahead+ seconds on, or stopped +at+ a time,
  # in a zone two hours east of UTC so that a time written without turning it to UTC shows.
  def with_clock
    real = Time.method(:now)
    clock = { ahead: 0, at: nil }
    Time.define_singleton_method(:now) do |*args, **options|
      (clock[:at] || (real.call(*args, **options) + clock[:ahead])).getlocal("+02:00")
    end
    yield clock
  ensure
    Time.define_singleton_method(:now, real)
  end

  def poll_raw(subject, file, plugin, **extra)
    query = URI.encode_www_form({ "file" => file, "plugin" => plugin }.merge(extra))
    within { subject.respond("GET", "/poll?#{query}", "") }
  end

  def poll(subject, file, plugin, **extra)
    status, _, body = poll_raw(subject, file, plugin, **extra)
    reply = status == 200 ? JSON.parse(body) : {}
    reply["op"] ? reply : nil
  end

  # Polls as +plugin+ until it is handed a command.
  def take(subject, file, plugin)
    within { loop { (command = poll(subject, file, plugin)) and break command } }
  end

  # Posts a command and gives back the thread that waits for its answer.
  def post_command(subject, operation: "status", **fields)
    later do
      subject.respond("POST", "/command", JSON.generate({ "op" => operation }.merge(fields.transform_keys(&:to_s))))
    end
  end

  def answer(subject, command, body = JSON.generate("ok" => true))
    subject.respond("POST", "/result/#{command["id"]}", body)
  end

  def files(subject) = JSON.parse(subject.respond("GET", "/health", "").last)["files"]

  # The id the bridge gave its first command, from its log: each run numbers its commands from a base of its own.
  def first_id(log) = log.string[/^command (\d+):/, 1]

  def lines(log) = log.string.lines(chomp: true)

  # --- routes ------------------------------------------------------------------------

  def test_health_and_preflight
    subject = bridge

    assert_equal 204, subject.respond("OPTIONS", "/poll", "").first
    status, _, body = subject.respond("GET", "/health", "")

    assert_equal [200, true], [status, JSON.parse(body)["ok"]]
  end

  def test_each_route_answers_only_its_own_method
    subject = bridge

    [%w[POST /health], %w[POST /poll], %w[GET /result/1], %w[GET /command], %w[POST /files/plan.json],
     %w[POST /plans], %w[GET /review], %w[GET /nowhere], %w[POST /nowhere]].each do |method, path|
      answered = within { subject.respond(method, path, "") }

      assert_equal [404, { "Content-Type" => "application/json" },
                    JSON.generate("error" => "no route #{method} #{path}")], answered
    end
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

  def test_files_never_leave_the_directory
    Dir.mktmpdir do |root|
      dir = File.join(root, "served")
      FileUtils.mkdir_p(File.join(dir, "screens"))
      File.write(File.join(dir, "plan.json"), "{}")
      File.write(File.join(root, "outside.json"), "{}")
      subject = bridge(dir)

      assert_equal [200, { "Content-Type" => "application/json" }, "{}"], subject.respond("GET", "/files/plan.json", "")
      %w[/files/../outside.json /files/missing.json /files/screens /files/../../etc/passwd].each do |path|
        assert_equal [404, { "Content-Type" => "application/json" },
                      JSON.generate("error" => "no file #{path.delete_prefix("/files/")}")],
                     subject.respond("GET", path, "")
      end
    end
  end

  def test_saves_a_review_the_plugin_sends
    Dir.mktmpdir do |root|
      log = StringIO.new
      subject = bridge(File.join(root, "tmp", "poetry-figma"), log: log)
      status, _, body = with_clock do |clock|
        clock[:at] = Time.utc(2026, 12, 14, 7, 30, 5)
        subject.respond("POST", "/review", JSON.generate("kind" => "poetry-figma-review", "tokens" => {}))
      end
      saved = File.join(root, "tmp", "poetry-figma", "figma-review-20261214-073005.json")

      assert_equal [200, { "ok" => true, "path" => "poetry-figma/figma-review-20261214-073005.json" }],
                   [status, JSON.parse(body)]
      assert_equal({ "kind" => "poetry-figma-review", "tokens" => {} }, JSON.parse(File.read(saved)))
      assert_equal ["review saved: figma-review-20261214-073005.json"], lines(log)
      assert_equal [422, { "Content-Type" => "application/json" },
                    JSON.generate("ok" => false, "error" => "not a Poetry review")],
                   subject.respond("POST", "/review", JSON.generate("op" => "status"))
      assert_equal [422, { "Content-Type" => "application/json" }, JSON.generate("ok" => false, "error" => "not JSON")],
                   subject.respond("POST", "/review", "{not json")
    end
  end

  # --- commands and their results ------------------------------------------------------

  def test_a_command_waits_for_the_plugins_result
    subject = bridge
    caller = post_command(subject)
    command = take(subject, "", "")

    assert_equal "status", command["op"]
    answer(subject, command, JSON.generate("ok" => true, "file" => "Untitled"))
    status, _, body = within { caller.value }

    assert_equal [200, "Untitled"], [status, JSON.parse(body)["file"]]
  end

  def test_a_command_given_up_on_never_reaches_a_plugin
    log = StringIO.new
    subject = bridge(log: log)
    status, _, body = within { subject.respond("POST", "/command", JSON.generate("op" => "eval", "wait" => 0.1)) }

    assert_equal [504, { "error" => "the plugin did not answer eval in time (is it running?)" }],
                 [status, JSON.parse(body)]
    # A plugin opening later (in another file) is handed nothing.
    assert_equal 204, poll_raw(subject, "", "").first
    assert_includes lines(log), "dropped #{first_id(log)}: its caller stopped waiting"

    # A command still waited on is handed over as before.
    caller = post_command(subject, wait: 5)
    answer(subject, take(subject, "", ""))

    assert_equal 200, within { caller.value }.first
  end

  # A result can arrive for a command given up on while it still waited in the queue: from a plugin working on a
  # command of another run of the bridge that had the same id, say. The result is dropped, and so is the command:
  # no plugin is handed it later, in whatever file it has open.
  def test_a_command_given_up_on_stays_dropped_when_a_result_for_it_arrives
    log = StringIO.new
    subject = bridge(log: log)

    assert_equal 504, within { subject.respond("POST", "/command", JSON.generate("op" => "eval", "wait" => 0)) }.first
    id = first_id(log)

    assert_equal 200, within { subject.respond("POST", "/result/#{id}", JSON.generate("ok" => true)) }.first
    assert_equal 204, poll_raw(subject, "", "").first
    assert_equal ["command #{id}: eval", %(result #{id}: 11 bytes {"ok":true}), "first poll",
                  "dropped #{id}: its caller stopped waiting"], lines(log)
  end

  # A plugin can still be working on a command when the bridge restarts, and post its result to the new run
  # before that run has given any command the same id. Each run numbers its commands from a random base of its
  # own, so the result matches none of them: the next command waits for the plugin it is handed to, and gets that
  # plugin's answer.
  def test_a_result_from_before_a_restart_is_not_handed_to_a_later_command
    before = bridge
    post_command(before, wait: 1)
    working = take(before, "", "a")
    subject = bridge

    assert_equal 200, answer(subject, working, JSON.generate("ok" => true, "from" => "the run before")).first
    caller = post_command(subject, wait: 5)
    answer(subject, take(subject, "", "a"), JSON.generate("ok" => true, "from" => "this run"))
    status, _, body = within { caller.value }

    assert_equal [200, "this run"], [status, JSON.parse(body)["from"]]
  end

  # Each run's ids start somewhere of their own, and are whole numbers that a plugin reading one as a number
  # (JavaScript's, exact up to 2^53) would keep whole.
  def test_each_run_numbers_its_commands_from_a_base_of_its_own
    firsts = Array.new(3) do
      log = StringIO.new
      within { bridge(log: log).respond("POST", "/command", JSON.generate("op" => "status", "wait" => 0)) }
      lines(log).first[/\Acommand (\d+): status\z/, 1]
    end

    assert_equal 3, firsts.compact.uniq.length
    firsts.each { assert_operator Integer(it), :<, 2**53 }
  end

  def test_a_command_with_no_time_left_gives_up_at_once
    subject = bridge
    with_clock do |clock|
      clock[:at] = Time.now

      status, = within(1) { subject.respond("POST", "/command", JSON.generate("op" => "status", "wait" => 0)) }

      assert_equal 504, status
    end
  end

  def test_a_command_naming_a_file_goes_to_that_files_plugin
    subject = bridge
    poll(subject, "vega·light", "a")
    poll(subject, "nova·dark", "b")
    caller = post_command(subject, file: "nova·dark", wait: 5)
    command = within do
      loop do
        assert_nil poll(subject, "vega·light", "a")
        (found = poll(subject, "nova·dark", "b")) and break found
      end
    end

    assert_equal "status", command["op"]
    answer(subject, command, JSON.generate("ok" => true, "file" => "nova"))
    status, _, body = within { caller.value }

    assert_equal [200, "nova"], [status, JSON.parse(body)["file"]]
  end

  def test_while_a_file_has_work_the_others_polls_give_up_their_connection
    subject = bridge(poll_wait: 3)
    with_clock do |clock|
      # Waiting at the bridge with nothing to do, it holds one of Figma's six connections.
      idle = later { subject.respond("GET", "/poll?file=vega%C2%B7light&plugin=a", "") }
      within { Thread.pass until idle.status == "sleep" }
      caller = post_command(subject, file: "nova·dark", wait: 5)
      status, _, body = within(1) { idle.value }

      assert_equal [200, { "wait" => Bridge::BACK_OFF }], [status, JSON.parse(body)]
      answer(subject, take(subject, "nova·dark", "b"))

      assert_equal 200, within { caller.value }.first
      # The file with work keeps its poll waiting, to the end of its wait.
      held = later { subject.respond("GET", "/poll?file=nova%C2%B7dark&plugin=b", "") }
      within { Thread.pass until held.status == "sleep" }
      clock[:ahead] = 3.5

      assert_equal 204, within { held.value }.first
    end
  end

  def test_a_command_naming_no_file_is_refused_while_two_files_are_open
    subject = bridge
    poll(subject, "vega·light", "a")
    poll(subject, "", "b")
    status, _, body = within { subject.respond("POST", "/command", JSON.generate("op" => "status", "wait" => 1)) }

    assert_equal 409, status
    assert_includes JSON.parse(body)["error"], "2 files (a file with no library, vega·light)"
    assert_equal([["", true], ["vega·light", true]], files(subject).map { [it["file"], it["open"]] })
  end

  def test_with_one_file_open_a_command_naming_none_goes_to_it
    subject = bridge
    poll(subject, "vega·light", "a")
    caller = post_command(subject, wait: 5)
    answer(subject, take(subject, "vega·light", "a"))

    assert_equal 200, within { caller.value }.first
  end

  def test_a_command_naming_no_file_counts_only_the_plugins_still_open
    subject = bridge
    with_clock do |clock|
      working = post_command(subject, file: "vega·light", wait: 1000)
      closed = take(subject, "vega·light", "old")
      # Opened again: the old one is closed though still busy, and the new one goes quiet.
      poll(subject, "vega·light", "new")
      poll(subject, "", "quiet")
      clock[:ahead] = 31
      poll(subject, "nova·dark", "b")
      caller = post_command(subject, wait: 5)
      answer(subject, take(subject, "nova·dark", "b"))

      assert_equal 200, within { caller.value }.first
      answer(subject, closed)
      within { working.value }
    end
  end

  def test_a_command_for_the_file_with_no_library_waits_for_that_files_plugin
    subject = bridge
    poll(subject, "vega·light", "a")
    poll(subject, "", "new")
    caller = post_command(subject, operation: "apply", file: "", wait: 5)
    command = within do
      loop do
        assert_nil poll(subject, "vega·light", "a")
        (found = poll(subject, "", "new")) and break found
      end
    end
    answer(subject, command)

    assert_equal ["apply", 200], [command["op"], within { caller.value }.first]
  end

  def test_a_command_given_up_on_frees_only_the_plugin_working_on_it
    subject = bridge
    given_up = post_command(subject, file: "vega·light", wait: 0.5)
    take(subject, "vega·light", "a")
    waited = post_command(subject, file: "nova·dark", wait: 5)
    command = take(subject, "nova·dark", "b")

    assert_equal 504, within { given_up.value }.first
    assert_equal([["nova·dark", true], ["vega·light", false]], files(subject).map { [it["file"], it["busy"]] })
    answer(subject, command)

    assert_equal 200, within { waited.value }.first
  end

  def test_a_result_frees_only_the_plugin_that_was_working_on_it
    subject = bridge
    first = post_command(subject, file: "vega·light", wait: 5)
    vega = take(subject, "vega·light", "a")
    second = post_command(subject, file: "nova·dark", wait: 5)
    nova = take(subject, "nova·dark", "b")

    assert_equal [200, { "Content-Type" => "application/json" }, JSON.generate("ok" => true)], answer(subject, vega)
    assert_equal([["nova·dark", true], ["vega·light", false]], files(subject).map { [it["file"], it["busy"]] })
    answer(subject, nova)

    assert_equal [200, 200], [within { first.value }.first, within { second.value }.first]
  end

  # --- polls ---------------------------------------------------------------------------

  def test_a_plugin_opened_again_in_its_file_ends_the_closed_ones_poll
    subject = bridge(poll_wait: 3)
    old = later { subject.respond("GET", "/poll?file=vega%C2%B7light&plugin=old", "") }
    within { Thread.pass until old.status == "sleep" }
    fresh = later { poll(subject, "vega·light", "new") }

    assert_equal [204, {}, ""], within(1) { old.value }
    caller = post_command(subject, file: "vega·light", wait: 5)
    command = within { fresh.value } || take(subject, "vega·light", "new")
    answer(subject, command)

    assert_equal 200, within { caller.value }.first
    assert_equal(["vega·light"], files(subject).map { it["file"] })
  end

  def test_a_poll_answers_no_content_only_once_its_wait_has_passed
    subject = bridge(poll_wait: 0)
    with_clock do |clock|
      clock[:at] = Time.now
      poller = later { subject.respond("GET", "/poll?file=vega&plugin=a", "") }
      within { Thread.pass until poller.status == "sleep" || !poller.alive? }
      caller = post_command(subject, file: "vega", wait: 5)
      status, _, body = within { poller.value }

      assert_equal [200, "status"], [status, JSON.parse(body)["op"]]
      answer(subject, JSON.parse(body))
      within { caller.value }
    end
  end

  def test_a_file_stays_busy_for_half_a_minute_after_its_last_result
    subject = bridge
    with_clock do |clock|
      poll(subject, "vega·light", "a")
      caller = post_command(subject, file: "nova·dark", wait: 100)
      command = take(subject, "nova·dark", "b")
      clock[:ahead] = 25
      answer(subject, command)
      within { caller.value }
      clock[:ahead] = 40

      assert_equal [200, { "Content-Type" => "application/json" }, JSON.generate("wait" => Bridge::BACK_OFF)],
                   poll_raw(subject, "vega·light", "a")
      clock[:ahead] = 56

      assert_equal 204, poll_raw(subject, "vega·light", "a").first
    end
  end

  def test_a_file_whose_work_ended_half_a_minute_ago_is_free
    subject = bridge
    with_clock do |clock|
      clock[:at] = start = Time.now
      caller = post_command(subject, file: "nova·dark", wait: 5)
      answer(subject, take(subject, "nova·dark", "b"))
      within { caller.value }
      clock[:at] = start + 30
      poller = later { subject.respond("GET", "/poll?file=vega&plugin=a", "") }
      within { Thread.pass until poller.status == "sleep" || !poller.alive? }

      assert_predicate poller, :alive?
      clock[:at] = start + 40

      assert_equal 204, within { poller.value }.first
    end
  end

  def test_a_result_for_a_command_that_named_no_file_leaves_every_file_free
    subject = bridge
    caller = post_command(subject, wait: 5)
    answer(subject, take(subject, "vega·light", "a"))
    within { caller.value }

    assert_equal 204, poll_raw(subject, "nova·dark", "b").first
  end

  # A bridge may be given a poll wait longer than a quiet plugin stays listed.
  def test_a_poll_held_past_its_plugins_listing_still_hands_over_a_command
    subject = bridge(poll_wait: 1000)
    with_clock do |clock|
      poller = later { subject.respond("GET", "/poll?file=vega&plugin=a", "") }
      within { Thread.pass until poller.status == "sleep" }
      clock[:ahead] = 601

      assert_empty files(subject)
      caller = post_command(subject, file: "vega", wait: 5)
      status, _, body = within { poller.value }

      assert_equal [200, "status"], [status, JSON.parse(body)["op"]]
      answer(subject, JSON.parse(body))

      assert_equal 200, within { caller.value }.first
    end
  end

  # --- the plugins it lists --------------------------------------------------------------

  def test_health_reports_each_plugin_in_utc_with_whether_it_is_open_busy_and_visible
    subject = bridge
    with_clock do
      poll(subject, "vega·light", "a", "visible" => "1")
      poll(subject, "nova·dark", "b")
      caller = post_command(subject, file: "nova·dark", wait: 5)
      command = take(subject, "nova·dark", "b")
      health = JSON.parse(subject.respond("GET", "/health", "").last)

      assert_match(/Z\z/, health["plugin"])
      assert_equal([["nova·dark", true, true, false], ["vega·light", true, false, true]],
                   health["files"].map { [it["file"], it["open"], it["busy"], it["visible"]] })
      assert(health["files"].all? { it["polled"].end_with?("Z") })
      answer(subject, command)
      within { caller.value }
    end
  end

  def test_a_plugin_quiet_for_half_a_minute_is_closed_and_after_ten_is_dropped
    subject = bridge
    with_clock do |clock|
      poll(subject, "vega·light", "a")
      clock[:ahead] = 31

      assert_equal([["vega·light", false]], files(subject).map { [it["file"], it["open"]] })
      clock[:ahead] = 601

      assert_empty files(subject)
    end
  end

  def test_a_plugin_working_on_a_command_stays_open_and_listed
    subject = bridge
    with_clock do |clock|
      caller = post_command(subject, file: "vega·light", wait: 1000)
      command = take(subject, "vega·light", "a")
      clock[:ahead] = 601

      assert_equal([["vega·light", true, true]], files(subject).map { [it["file"], it["open"], it["busy"]] })
      answer(subject, command)

      assert_equal 200, within { caller.value }.first
    end
  end

  def test_a_plugin_is_open_under_half_a_minute_and_listed_up_to_ten
    subject = bridge
    with_clock do |clock|
      clock[:at] = start = Time.now
      caller = post_command(subject, file: "vega·light", wait: 5)
      answer(subject, take(subject, "vega·light", "a"))
      within { caller.value }
      clock[:at] = start + 30

      assert_equal([false], files(subject).map { it["open"] })
      clock[:at] = start + 600

      assert_equal(["vega·light"], files(subject).map { it["file"] })
      clock[:at] = start + 600.5

      assert_empty files(subject)
    end
  end

  def test_a_plugin_closed_moments_ago_that_polls_again_is_kept_beside_the_new_one
    subject = bridge
    poll(subject, "vega·light", "old")
    poll(subject, "vega·light", "new")
    files(subject)
    poll(subject, "vega·light", "old")

    assert_equal(%w[vega·light vega·light], files(subject).map { it["file"] })
  end

  def test_a_plugin_closed_a_minute_ago_that_polls_again_opens_anew
    subject = bridge
    with_clock do |clock|
      poll(subject, "vega·light", "old")
      poll(subject, "vega·light", "new")
      clock[:ahead] = 60
      files(subject)
      poll(subject, "vega·light", "old")

      assert_equal([["vega·light", true]], files(subject).map { [it["file"], it["open"]] })
    end
  end

  # --- the log -----------------------------------------------------------------------------

  def test_the_log_follows_a_command_from_caller_to_plugin_and_back
    log = StringIO.new
    subject = bridge(log: log)
    poll(subject, "vega·light", "a")
    poll(subject, "vega·light", "a")
    caller = post_command(subject, file: "vega·light", wait: 5)
    command = take(subject, "vega·light", "a")
    answer(subject, command)
    within { caller.value }
    id = command["id"]

    assert_equal ["first poll", "plugin open in vega·light", "command #{id}: status for vega·light",
                  "handed #{id} to vega·light", %(result #{id}: 11 bytes {"ok":true})], lines(log)
  end

  def test_the_log_names_the_file_with_no_library
    log = StringIO.new
    subject = bridge(log: log)
    poll(subject, "", "new")
    named = post_command(subject, operation: "apply", file: "", wait: 5)
    one = take(subject, "", "new")["id"]
    answer(subject, "id" => one)
    within { named.value }
    unnamed = post_command(subject, wait: 5)
    two = take(subject, "", "new")["id"]
    answer(subject, "id" => two)
    within { unnamed.value }

    # A run counts up by one from its base.
    assert_equal Integer(one) + 1, Integer(two)
    assert_equal ["first poll", "command #{one}: apply for the file with no library",
                  "handed #{one} to the file with no library", %(result #{one}: 11 bytes {"ok":true}),
                  "command #{two}: status", "handed #{two} to the file with no library",
                  %(result #{two}: 11 bytes {"ok":true})], lines(log)
  end

  def test_the_log_notes_a_poll_after_more_than_half_a_minute_idle
    log = StringIO.new
    subject = bridge(log: log, poll_wait: 0)
    with_clock do |clock|
      poll(subject, "", "a")
      clock[:ahead] = 30
      poll(subject, "", "a")
      clock[:ahead] = 61
      poll(subject, "", "a")
    end

    assert_equal ["first poll", "poll after 31s idle"], lines(log)
  end

  def test_a_result_is_logged_whole_only_under_two_thousand_bytes
    log = StringIO.new
    subject = bridge(log: log)
    subject.respond("POST", "/result/7", "x" * 1999)
    subject.respond("POST", "/result/8", "x" * 2000)

    assert_equal ["result 7: 1999 bytes #{"x" * 1999}", "result 8: 2000 bytes"], lines(log)
  end

  def test_a_log_written_to_a_file_is_flushed_at_each_line
    Dir.mktmpdir do |dir|
      path = File.join(dir, "bridge.log")
      File.open(path, "w") do |log|
        bridge(log: log).respond("POST", "/result/7", "{}")

        assert_equal "result 7: 2 bytes {}\n", File.read(path)
      end
    end
  end

  # --- serving ----------------------------------------------------------------------------

  def ipv6?
    TCPServer.new("::1", 0).close
    true
  rescue SystemCallError
    false
  end

  # The sockets +opened+ gives, closed after the block.
  def closing(opened)
    servers = opened.call
    yield servers
  ensure
    servers&.each(&:close)
  end

  def test_listens_on_both_loopback_addresses
    skip "this machine has no IPv6 loopback" unless ipv6?

    closing(-> { bridge.listen }) do |servers|
      assert_equal(%w[AF_INET AF_INET6], servers.map { |server| server.addr.first })
    end
  end

  def test_listens_on_ipv4_alone_when_ipv6_cannot_take_the_port
    skip "this machine has no IPv6 loopback" unless ipv6?

    closing(-> { [TCPServer.new("::1", 0)] }) do |(taken)|
      closing(-> { Bridge.new(port: taken.addr[1], log: nil).listen }) do |servers|
        assert_equal([["AF_INET", taken.addr[1]]], servers.map { |server| server.addr.first(2) })
      end
    end
  end

  # Runs the bridge, yields its IPv4 port, the thread running it and how many sockets it opened, then stops it.
  def serving(dir, log)
    subject = Served.new(port: 0, dir: dir, log: log, poll_wait: 0.05)
    before = Thread.list
    runner = later { subject.run }
    within { Thread.pass until subject.servers }
    yield subject.servers.first.addr[1], runner, subject.servers.length
  ensure
    (Thread.list - before).each { |thread| thread.kill.join }
    subject&.servers&.each(&:close)
  end

  # Sends +request+ as it is and reads the whole answer.
  def exchange(port, request)
    within do
      TCPSocket.open("127.0.0.1", port) do |socket|
        socket.write(request)
        socket.close_write
        socket.read
      end
    end
  end

  def test_serves_each_request_over_http_on_the_loopback
    Dir.mktmpdir do |dir|
      log = StringIO.new
      serving(dir, log) do |port, runner, sockets|
        review = JSON.generate("kind" => "poetry-figma-review")
        head, body = exchange(port, "POST /review HTTP/1.1\r\nHost: localhost\r\nContent-Type: application/json\r\n" \
                                    "Content-Length: #{review.bytesize}\r\n\r\n#{review}").split("\r\n\r\n", 2)

        assert_equal ["HTTP/1.1 200 OK", "Content-Length: #{body.bytesize}", "Connection: close",
                      "Access-Control-Allow-Origin: *", "Access-Control-Allow-Methods: GET, POST, OPTIONS",
                      "Access-Control-Allow-Headers: Content-Type", "Content-Type: application/json"],
                     head.split("\r\n")
        assert JSON.parse(body)["ok"]
        # A header written with a space before its colon is read all the same.
        spaced = exchange(port, "POST /review HTTP/1.1\r\nContent-Length : #{review.bytesize}\r\n\r\n#{review}")

        assert_equal({ "ok" => true }, JSON.parse(spaced.split("\r\n\r\n", 2).last).slice("ok"))
        assert_equal "HTTP/1.1 404 Not Found\r\n", exchange(port, "GET /nowhere HTTP/1.1\r\n\r\n").lines.first
        failed = exchange(port, "POST /command HTTP/1.1\r\nContent-Length: 4\r\n\r\nnope")

        assert_equal "HTTP/1.1 500 Internal Server Error\r\n", failed.lines.first
        assert_includes failed.split("\r\n\r\n", 2).last, "unexpected"
        # A connection closed before it asked anything is closed in turn, unanswered.
        assert_equal "", exchange(port, "")
        assert_predicate runner, :alive?
        assert_equal "poetry-figma bridge on http://localhost:0 (#{sockets} loopback sockets)", lines(log).first
        assert(lines(log).any? { |line| line.start_with?("bridge error: JSON::ParserError: ") })
      end
    end
  end
end
