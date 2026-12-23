# frozen_string_literal: true

require "time"

module Gate
  # One run of the gate over a checkout: what the command line asks for is
  # planned, printed, run and remembered here (runner.rb says what the gate
  # is for).
  class Session
    # What a unit's line says when its files moved under it.
    MOVED = "not remembered: its files changed while it ran"
    # The most units the closing lines name as not reached. More are counted: `--plan` names each.
    FEW = 3

    # @param root [String] the checkout
    # @param options [Options]
    # @param out [IO]
    # @param versions [Versions] the Ruby, the Node and the browser the units run
    def initialize(root, options, out, versions: Versions.new(root, Run::CLEAN))
      @root = root
      @options = options
      @out = out
      @family = Family.new(root)
      @store = Store.new
      @key = Key.new(@family, versions)
      @recorded = Mutex.new
    end

    # @return [Integer] 0 when every unit the change reaches passed, now or earlier, else 1
    def call
      plan = Plan.new(entries)
      @out.puts heading, plan.lines(@options.plan ? Plan::STATES.keys : %i[run passed])
      return 0 if @options.plan

      results = plan.to_run.empty? ? [] : run(plan)
      @store.prune
      @out.puts closing(plan, results)
      results.all?(&:passed?) ? 0 : 1
    end

    private

    # @return [Array<Unit>] every unit, or the ones the command line names
    # @raise [Failure] when it names one there is not
    def units
      all = Units.all(@family)
      unknown = @options.units - all.map(&:name)
      raise Failure, "no such unit: #{unknown.join(", ")} (there are #{all.map(&:name).join(", ")})" if unknown.any?

      @options.units.empty? ? all : all.select { |unit| @options.units.include?(unit.name) }
    end

    def reach
      return Reach.everything(@family, "--all") if @options.all
      return Reach.everything(@family, "named on the command line") unless @options.since

      Reach.new(@family, changed)
    end

    def changed = @changed ||= Reach.changed(@root, @options.since)

    def heading
      head = "HEAD #{Git.head(@root)[0, 8]}"
      return "gate: #{changed.size} paths changed since #{@options.since} (#{head})" if @options.since && !@options.all

      "gate: #{@options.all ? "every unit" : "the units named"} (#{head})"
    end

    # @return [Array<Plan::Entry>] each unit with why it is reached, its key and the pass remembered for it
    def entries
      reach = self.reach
      @digests = Content.read(@root).digests(@family)
      units.map do |unit|
        why = reach.why(unit)
        key = why && @key.of(unit, @digests)
        Plan::Entry.new(unit, why, key, (@store.pass(key) if key && recalled?(unit)))
      end
    end

    # @return [Boolean] whether a pass of the unit may stand for a run
    def recalled?(unit) = !@options.fresh && kept?(unit)

    # @return [Boolean] whether a pass of the unit is remembered: not while it reads a checkout outside the tree
    def kept?(unit) = unit.outside.nil? || ENV[unit.outside].to_s.empty?

    # @return [Array<Result>] what each unit did, in the plan's order
    def run(plan)
      units = plan.to_run.map(&:unit)
      @out.puts "running #{units.size}, #{@options.jobs} at a time; logs in #{logs}"
      runner = Run.new(root: @root, logs: logs, jobs: @options.jobs, out: @out)
      runner.call(slowest_first(units)) { |result| remember(result) }.sort_by { |result| units.index(result.unit) }
    end

    # @return [Array<Unit>] the units by how long each last took, the ones never timed first
    def slowest_first(units)
      seconds = @store.seconds
      units.each_with_index.sort_by { |unit, index| [-seconds.fetch(unit.name, Float::INFINITY), index] }.map(&:first)
    end

    def logs
      @logs ||= File.expand_path(@options.logs || File.join(@root, "tmp", "gate", Time.now.strftime("%Y%m%d-%H%M%S")))
    end

    # Remembers a pass, unless the unit's files are no longer the ones it
    # was started on: what ran then is neither that content nor this.
    #
    # @return [String, nil] why the pass is not remembered, when it is not
    def remember(result)
      unit = result.unit
      return unless result.passed?
      return "not remembered: it reads #{unit.outside}" unless kept?(unit)

      after = Content.read(@root).digests(@family)
      return MOVED if @key.content(unit, after) != @key.content(unit, @digests)

      @recorded.synchronize { @store.record(@key.of(unit, after), pass(result)) }
      nil
    end

    def pass(result)
      { "unit" => result.unit.name, "at" => Time.now.utc.iso8601, "commit" => Git.head(@root),
        "uncommitted" => !Git.read(@root, "status", "--porcelain").empty?, "seconds" => result.seconds,
        "checkout" => @root }
    end

    # @return [Array<String>] which units ran now, which passed earlier, which were not reached, and the verdict
    def closing(plan, results)
      earlier = plan.passed.map { |entry| "#{entry.unit.name} (#{Plan.earlier(entry.pass)})" }
      [listed("ran now", results.map { |result| ran(result) }), listed("passed earlier", earlier),
       unreached(plan), verdict(plan, results)]
    end

    def unreached(plan)
      names = plan.unreached.map { |entry| entry.unit.name }
      return listed("not reached", names) if names.size <= FEW

      "not reached: #{names.size} of #{plan.entries.size} units (--plan names them)"
    end

    def ran(result) = "#{result.unit.name} exit #{result.status} (#{result.seconds} s)"

    def listed(title, items) = "#{title}: #{items.empty? ? "none" : items.join(", ")}"

    def verdict(plan, results)
      failed = results.reject(&:passed?)
      return "gate: passed (#{results.size} ran now, #{plan.passed.size} passed earlier)" if failed.empty?

      "gate: FAILED: #{failed.map { |result| "#{result.unit.name} (exit #{result.status}, #{result.log})" }.join(", ")}"
    end
  end
end
