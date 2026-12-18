# frozen_string_literal: true

require "test_helper"
require "json"
require "stringio"
require "tmpdir"
require "fileutils"
require "poetry/agent/cli"

module Poetry
  module Agent
    # The command line held to its promises over generated lines, not chosen
    # ones: words nobody would type, options where they do not belong, bytes
    # that are no text. The lines come from a seed, so a run repeats, and a
    # failure prints the line with the seed and the count that made it.
    # A longer run, or another seed:
    #
    #   POETRY_FUZZ_RUNS=20000 POETRY_FUZZ_SEED=7 bundle exec ruby -Itest test/poetry/agent/cli_fuzz_test.rb
    #
    # Only commands that read are run. A command that writes, boots the app,
    # serves or opens a browser is never reached, and a command added later
    # has to be put on one list or the other before this passes.
    class CLIFuzzTest < Minitest::Test
      ROOT = Poetry::Core::CLI
      # The commands that only read, which the lines are made of.
      READS = %w[help manifest version start build list show search icons guide check feedback].freeze
      # The commands no generated line may run, and the switch that boots the app.
      NEVER = %w[screenshot mcp add update install editor rename registry audit design diff verify doctor].freeze
      BOOT = "--boot"
      VIEW = "app/views/orders/index.html.erb"
      # Words for any place in a line: names, near-names, paths that leave
      # the app, numbers that are none, markup, and text a shell would act on.
      WORDS = [
        "button", "dialog", "modal", "buton", "pricing", "data_table", "date picker", "", " ", "blocks", "recipes",
        "widgets", "poetry", "poetry-design", "deciding", "references/deciding.md", "references/forms.md",
        "references/forms/button.md", "references/blocks/pricing.md", "references/forms/nope.md",
        "../../../etc/passwd", "/etc/passwd", "references/../SKILL.md", "brief", "detailed", "full", "nope",
        "component", "block", "icon", "guide", "0", "-1", "3", "99999999999999999999999", "1.5", "abc", "HEAD",
        "no-such-rev", "app/views/nope.html.erb", VIEW, "app/views", ".", "..", "~", "*", "variant", "probe", "plan",
        "direct", %(<%= poetry_button(variant: :nope) { "Pay" } %>), %(<%= poetry_button { "Pay" } %>), "<%",
        "<%= %>", "%>", %(<div class="bg-red-500">x</div>), "<%= poetry_nope %>", "<% raise 'boom' %>", "\u0000",
        "\xFF".b.force_encoding(Encoding::UTF_8), "caf\xC3\xA9".b, "バッジに警告", "İKſ", "a" * 12_000, "'; rm -rf /",
        "$(id)", "`id`", "\n", "\t", "a\nb", "--", "-", "---", "-x"
      ].freeze
      # Options for any place in a line: the ones every command takes, ones
      # some command takes, and ones nothing takes.
      FLAGS = %w[--json --json --help --version --detail --block --limit --kind --file --source --since --changed
                 --design --step --component --wanted --workaround --nope --detail=full --detail= --limit=x --limit=2
                 --kind=widget --json=1 --source=x --file=references/deciding.md].freeze
      # What only a fault inside a command says. Looked for in a refusal,
      # never in an answer: the guidance may name an exception.
      LEAK = /\b(?:NoMethodError|TypeError|NameError|KeyError|ArgumentError|FrozenError|Errno::\w+|SystemStackError|
                 EncodingError|Encoding::\w+Error|JSON::\w+|undefined\smethod|nil:NilClass|\.rb:\d+:in\b)/x

      def test_every_command_is_one_that_reads_or_one_never_run
        assert_empty ROOT.commands.keys - READS - NEVER,
                     "sort a new command into READS or NEVER before the generated lines can reach it"
        assert_empty READS & NEVER
      end

      def test_every_generated_line_gets_an_answer_the_command_line_promises
        seed = Integer(ENV.fetch("POETRY_FUZZ_SEED", "20261203"))
        runs = Integer(ENV.fetch("POETRY_FUZZ_RUNS", "600"))
        random = Random.new(seed)
        problems = in_app(VIEW => %(<%= poetry_button { "Pay" } %>\n)) do
          Array.new(runs) { line(random) }.select { |argv| safe?(argv) }.flat_map do |argv|
            broken(argv).map { |problem| "#{problem}\n    #{shown(argv)}" }
          end
        end

        assert_empty problems.uniq { |problem| problem[0, 60] }.first(8),
                     "#{problems.size} broken promise(s) over #{runs} lines from seed #{seed}"
      end

      # The guard itself: what a line may never hold.
      def test_a_line_that_would_write_boot_or_serve_is_never_run
        refute safe?(%w[install]), "a command that writes"
        refute safe?(%w[--json mcp]), "a command that serves, behind an option"
        refute safe?(%w[check --boot]), "the switch that boots the app"
        refute safe?(%w[check --boot=1]), "the same switch, written with a value"
        assert safe?(%w[check --source x])
        assert safe?(%w[--nope]), "no command at all is only a refusal"
      end

      private

      # One generated line: a command (now and then a word that is none),
      # then up to five words and options, the command's own options among them.
      def line(random)
        pick = ->(list) { list[random.rand(list.size)] }
        first = random.rand < 0.9 ? pick.call(READS) : pick.call(WORDS + FLAGS)
        own = ROOT.commands[first]&.options.to_a.map { |option| "--#{option.name}" } - [BOOT]
        rest = Array.new(random.rand(0..5)) do
          roll = random.rand
          if roll < 0.3 && own.any? then written(pick.call(own), random, pick)
          elsif roll < 0.45 then pick.call(FLAGS)
          else
            pick.call(WORDS)
          end
        end
        random.rand < 0.1 ? [pick.call(FLAGS), first, *rest] : [first, *rest]
      end

      # An option as it may be written: bare, or with a value after an equals sign.
      def written(option, random, pick)
        random.rand < 0.5 ? option : "#{option}=#{pick.call(WORDS)}"
      end

      # Whether a line may be run: its command only reads, and nothing in it boots the app.
      def safe?(argv)
        command = argv.find { |word| !word.start_with?("-") }
        !NEVER.include?(command) && argv.none? { |word| word.start_with?(BOOT) }
      end

      # Runs one line and names each promise its answer broke.
      def broken(argv)
        out = StringIO.new
        err = StringIO.new
        status = ROOT.run(argv, out: out, err: err)
        problems = [0, 1].include?(status) ? [] : ["a status that is neither 0 nor 1: #{status.inspect}"]
        json = argv.take_while { |word| word != "--" }.include?("--json")
        problems + send(json ? :broken_document : :broken_text, out.string, err.string, status)
      rescue Exception => e # rubocop:disable Lint/RescueException
        ["an exception left the command line: #{e.class}: #{e.message[0, 120]}"]
      end

      # The promises of an answer under --json: one document, in one of two shapes.
      def broken_document(out, err, status)
        document = JSON.parse(out)
        return ["--json answered with something that is no document: #{out[0, 80].inspect}"] unless document.is_a?(Hash)

        problems = []
        problems << "text on the error stream under --json: #{err[0, 120]}" unless err.empty?
        problems << "a document without the envelope's version" unless document["poetry"] == ROOT::ENVELOPE
        problems + (document.key?("error") ? broken_refusal(document, status) : broken_success(document, status))
      rescue JSON::ParserError => e
        ["--json did not answer with one JSON document: #{e.message[0, 80]} | #{out[0, 80].inspect}"]
      end

      def broken_refusal(document, status)
        code = document["code"]
        problems = []
        problems << "an error code off the list: #{code.inspect}" unless ROOT::ERROR_CODES.key?(code)
        problems << "ERR_UNKNOWN, a fault the command did not expect: #{document["error"].to_s[0, 160]}" if
          code == "ERR_UNKNOWN"
        problems << "an error with status #{status}" unless status == 1
        problems << "an internal error's words in a refusal: #{document["error"][LEAK]}" if document["error"].to_s[LEAK]
        problems
      end

      def broken_success(document, status)
        problems = []
        members = document.keys
        problems << "a success whose members are #{members.inspect}" unless members == %w[poetry type data meta]
        ok = document.dig("meta", "ok")
        problems << "a status of #{status} where the document says ok is #{ok.inspect}" unless status == (ok ? 0 : 1)
        problems
      end

      # The promises of an answer in text.
      def broken_text(out, err, status)
        problems = []
        problems << "nothing printed at all" if out.empty? && err.empty?
        problems << "a failure with no Error line and no answer" if
          status == 1 && out.empty? && !err.start_with?("Error: ")
        problems << "an error that is a Ruby exception's name: #{err[0, 160]}" if
          err.match?(/\AError: [A-Z]\w+(?:::\w+)*: /)
        problems << "an internal error's words in a refusal: #{err[LEAK]}" if err[LEAK]
        problems
      end

      # A line as it is printed in a failure: long words cut, bytes escaped.
      def shown(argv)
        argv.map { |word| word.size > 60 ? "#{word[0, 60]}...(#{word.size})" : word }.inspect
      end

      # Runs the block with the command line working in a throwaway app
      # that holds the given files, and with standard input held shut.
      def in_app(files)
        gemfile = ENV.fetch("BUNDLE_GEMFILE", nil)
        input = $stdin
        Dir.mktmpdir do |dir|
          files.each do |path, content|
            FileUtils.mkdir_p(File.dirname(File.join(dir, path)))
            File.write(File.join(dir, path), content)
          end
          File.write(File.join(dir, "Gemfile"), "")
          ENV["BUNDLE_GEMFILE"] = File.join(dir, "Gemfile")
          CLI.instance_variable_set(:@server, nil)
          $stdin = shut
          yield
        end
      ensure
        $stdin = input
        ENV["BUNDLE_GEMFILE"] = gemfile
        CLI.instance_variable_set(:@server, nil)
      end

      # A standard input that fails when anything reads it.
      def shut
        held = Object.new
        def held.method_missing(name, *) = raise("a command read standard input (#{name})")
        def held.respond_to_missing?(*) = true
        held
      end
    end
  end
end
