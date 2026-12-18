# frozen_string_literal: true

require "test_helper"
require "digest"
require "tmpdir"
require "generators/poetry/check_hook"

module Poetry
  # The check hook's script as an app holds it after a gem update: this
  # version's, an earlier version's as that version wrote it, or one the
  # app edited. The fixtures are the scripts earlier versions wrote, byte
  # for byte.
  class CheckHookTest < Minitest::Test
    HOOK = Generators::CheckHook
    FIXTURES = Dir.glob(File.expand_path("../fixtures/check_hooks/*.txt", __dir__)).freeze
    # The script this version writes. When it changes, the digest it had
    # goes into CheckHook::EARLIER and its text into the fixtures: an app
    # that holds it then gets the new one without a question.
    CURRENT = "e81f430be3faad6ed9935079601b474b534a00c3810d427a84a7224b13b7c443"

    def test_every_earlier_digest_is_the_digest_of_a_script_an_earlier_version_wrote
      held = FIXTURES.to_h { |file| [Digest::SHA256.file(file).hexdigest, File.basename(file, ".txt")] }

      assert_equal({ "45681cccf74d666b42f750900f8b4c105f2fa8199bca8017dbcf9f7274891399" => "0.0.2-to-0.1.13",
                     "ce1d33a9c039f63df7d469ef160653d0de00039bbcb6312c3741af8afc7d847c" => "before-0.2.0-first",
                     "08f8145c080c6bc07ab978e69954d1da3b051739163710a09c7ffb4badee6db6" => "before-0.2.0-second",
                     "bacd02eb677ef729a72915a5538a446154db2f7ef1ef461780abf695d9ef65b0" => "0.2.0" }, held)
      assert_equal held.keys.sort, HOOK::EARLIER.keys.sort
      assert_equal ["0.0.2 to 0.1.13", "0.2.0", "0.2.0 before its release"], HOOK::EARLIER.values.uniq.sort
      assert_predicate HOOK::EARLIER, :frozen?
    end

    def test_the_script_this_version_writes_is_the_one_pinned_here_and_no_earlier_one
      digest = Digest::SHA256.file(HOOK::TEMPLATE).hexdigest

      assert_equal CURRENT, digest, "the script changed: add the digest it had to CheckHook::EARLIER and its " \
                                    "text to test/fixtures/check_hooks, then pin the new one here"
      refute_includes HOOK::EARLIER.keys, digest
    end

    def test_a_script_is_this_versions_an_earlier_versions_edited_or_missing
      Dir.mktmpdir("hook") do |dir|
        script = File.join(dir, "poetry-check-hook")

        assert_equal [:missing, nil], [HOOK.state(script), HOOK.written_by(script)]
        assert_equal :missing, HOOK.state(dir), "a folder of that name is no script"
        assert_nil HOOK.written_by(dir)
        File.binwrite(script, File.binread(HOOK::TEMPLATE))

        assert_equal [:current, nil], [HOOK.state(script), HOOK.written_by(script)]
        FIXTURES.each do |earlier|
          File.binwrite(script, File.binread(earlier))

          assert_equal :earlier, HOOK.state(Pathname(script)), earlier
        end
        File.binwrite(script, "#{File.binread(FIXTURES.first)}# ours\n")

        assert_equal [:edited, nil], [HOOK.state(script), HOOK.written_by(script)]
      end
    end

    def test_an_earlier_script_is_named_by_the_versions_that_wrote_it
      named = FIXTURES.to_h { |file| [File.basename(file, ".txt"), HOOK.written_by(file)] }

      assert_equal({ "0.0.2-to-0.1.13" => "0.0.2 to 0.1.13", "0.2.0" => "0.2.0",
                     "before-0.2.0-first" => "0.2.0 before its release",
                     "before-0.2.0-second" => "0.2.0 before its release" }, named)
    end
  end
end
