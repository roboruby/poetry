# frozen_string_literal: true

require "stringio"
require_relative "gate_tree"
require_relative "../../tools/gate/runner"

# The gate run over the small family (gate_tree.rb), for the tests of a
# whole run: `bundle` and `npm` are commands that write down how they were
# started and then do what a `.during` file in their folder says, the
# store and the pool of slots are folders of the test's own, and the
# versions are a machine's that never changes.
module GateRuns
  include GateTree

  # Writes its name, its arguments, its folder, the workers it was told
  # and the Gemfile it was handed, then runs the folder's `.during`.
  COMMAND = <<~SH
    #!/bin/sh
    name=$(basename "$0")
    workers="${PARALLEL_WORKERS:-}${VITEST_MAX_WORKERS:-}"
    echo "$name $* in $(basename "$PWD") workers=$workers gemfile=${BUNDLE_GEMFILE:-none}" >> "$GATE_CALLS"
    echo "output of $name $*"
    if [ -f .during ]; then . ./.during; fi
  SH
  # The versions of a machine, as the key asks for them.
  Machine = Struct.new(:ruby_version, :node_version, :browser) do
    def ruby(_dir) = ruby_version
    def node(_dir) = node_version
  end
  MACHINE = Machine.new("ruby 4.0.9", "v26.15.0", "159")

  private

  # The small family with its commands, store and pool, for the block.
  #
  # @yieldparam root [String]
  def in_gated_tree(slots: "8")
    in_tree do |root|
      Dir.mktmpdir do |dir|
        @beside = File.realpath(dir)
        with_env(surroundings(slots)) { yield root }
      end
    end
  end

  def surroundings(slots)
    %w[bundle npm].each do |name|
      write(@beside, "bin/#{name}", COMMAND)
      FileUtils.chmod(0o755, File.join(@beside, "bin", name))
    end
    { "PATH" => "#{@beside}/bin#{File::PATH_SEPARATOR}#{ENV.fetch("PATH")}", "GATE_CALLS" => "#{@beside}/calls",
      "POETRY_GATE_CACHE" => "#{@beside}/store", "HEAVY_SLOTS" => slots, "HEAVY_SLOTS_DIR" => "#{@beside}/slots",
      "HEAVY_SLOTS_HELD" => nil, "BUNDLE_GEMFILE" => "/another/Gemfile", "POETRY_COMMUNITY_REGISTRY" => nil,
      "JUMPSTART_PRO_PATH" => nil }
  end

  # @return [Array(Integer, String)] the gate's exit status and what it printed
  def gate(root, *arguments)
    out = StringIO.new
    options = Gate.parse([*arguments, "--logs", File.join(@beside, "logs")])
    [Gate::Session.new(root, options, out, versions: MACHINE).call, out.string]
  end

  # @return [Array<String>] the folders whose commands have run so far, in the order they started
  def ran = calls.map { |call| "#{call[/\A\w+/]} #{call[/ in (\S+)/, 1]}" }

  # @return [Array<String>] how each command was started
  def calls = File.exist?("#{@beside}/calls") ? File.readlines("#{@beside}/calls", chomp: true) : []

  # Forgets the commands run so far.
  def forget_calls = FileUtils.rm_f("#{@beside}/calls")
end
