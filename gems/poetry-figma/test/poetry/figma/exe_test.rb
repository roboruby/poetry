# frozen_string_literal: true

require "test_helper"
require "open3"
require "rbconfig"
require "tmpdir"

# The executable started with no locale, as a cron job or a tool that starts
# it with an empty environment would: Ruby then tags what it reads, and the
# command line's words, as US-ASCII.
class ExeTest < Minitest::Test
  include FigmaFixtures

  EXE = File.expand_path("../../../exe/poetry-figma", __dir__)
  NO_LOCALE = { "LANG" => "C", "LC_ALL" => "C" }.freeze

  def run_exe(*words, env: NO_LOCALE)
    Open3.capture3(env, RbConfig.ruby, EXE, *words)
  end

  # The checkout design with an accent and a "·" in its heading.
  def accented_snapshot(dir)
    snapshot = File.read(File.join(FIXTURES, "snapshot.json"), encoding: "UTF-8")
                   .sub('"characters": "Checkout"', '"characters": "Caisse · café"')
    File.join(dir, "snapshot·café.json").tap { |path| File.write(path, snapshot) }
  end

  def test_erb_reads_its_files_as_utf8_where_no_locale_is_set
    Dir.mktmpdir do |dir|
      out, err, status = run_exe("erb", accented_snapshot(dir), File.join(FIXTURES, "plan-code.json"))

      assert_predicate status, :success?, err
      assert_includes out.force_encoding(Encoding::UTF_8), "Caisse · café"
    end
  end

  def test_a_word_that_is_not_utf8_is_refused_by_name
    _out, err, status = run_exe("erb", "caf\xE9.json".b, File.join(FIXTURES, "plan-code.json"))

    refute_predicate status, :success?
    assert_includes err, %(poetry-figma: "caf\\xE9.json" is not UTF-8 text)
  end

  def test_the_file_named_in_the_environment_is_read_as_utf8
    _out, err, status = run_exe("send", "status", env: NO_LOCALE.merge("POETRY_FIGMA_FILE" => "caf\xE9".b))

    refute_predicate status, :success?
    assert_includes err, %(poetry-figma: "caf\\xE9" is not UTF-8 text)
  end

  # The plugin reaches the bridge at localhost:4141 alone, so a bridge asked for another port is refused, saying why,
  # before it listens anywhere (a bridge that did start is stopped after a while, and fails the test).
  def test_the_bridge_refuses_a_port_and_says_why
    Open3.popen3(RbConfig.ruby, EXE, "bridge", "--port", "5000") do |input, out, err, thread|
      input.close
      stopped = thread.join(30)
      Process.kill("KILL", thread.pid) unless stopped

      assert stopped, "the bridge started on a port the plugin never reaches"
      refute_predicate thread.value, :success?
      assert_empty out.read
      assert_equal "poetry-figma: the bridge takes no --port. The Figma plugin reaches it at localhost:4141 alone " \
                   "(Figma fixes a plugin's addresses when it is built), so it always listens on that port: free it " \
                   "if something else holds it.\n", err.read
    end
  end
end
