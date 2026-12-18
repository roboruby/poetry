# frozen_string_literal: true

require "digest"
require "open3"
require "pathname"
require_relative "dry_run"

module Poetry
  module Ui
    # The writing commands of `bin/poetry`: each runs a generator or a rake
    # task this gem ships, through the app's own `bin/rails`, and holds it
    # to three rules the generators and tasks do not share on their own.
    #
    # - **A dry run.** `--dry-run` names the files a run would write and
    #   writes none: a generator's own pretend mode, a task's `DRY_RUN=1`.
    #   With `--force` it names the files the run would overwrite as
    #   written, since that run refuses nothing.
    # - **A receipt.** A real run answers with the files that changed, read
    #   from the tree before and after, never from what the job printed.
    # - **Never a question.** A generator that would overwrite a file the
    #   app changed is refused before anything is written, and the refusal
    #   names `--force`. The question Thor would ask is never asked: every
    #   run is told its answer.
    #
    # Stdlib only: the job itself boots the app, in a process of its own.
    #
    # @api private
    module Jobs
      # A job that could not run, or stopped.
      class Failed < StandardError
        # The job's output, as far as it got.
        #
        # @return [String]
        attr_reader :output

        # The files it wrote before it stopped.
        #
        # @return [Array<Hash>]
        attr_reader :files

        # A failure with what the job left behind.
        #
        # @param message [String]
        # @param output [String] the job's output
        # @param files [Array<Hash>] the files it wrote before it stopped
        def initialize(message, output: "", files: [])
          super(message)
          @output = output
          @files = files
        end
      end

      # A generator that would overwrite files the app changed.
      class Conflict < StandardError
        # The files in the way, from the app's root.
        #
        # @return [Array<String>]
        attr_reader :paths

        # A conflict over these files.
        #
        # @param paths [Array<String>]
        def initialize(paths)
          super("#{paths.join(", ")} #{paths.size == 1 ? "differs" : "differ"} from what the command would " \
                "write; nothing was written")
          @paths = paths
        end
      end

      # What a run did, or would do.
      #
      # @!attribute line
      #   The line that was run, as a person would type it.
      #   @return [String]
      # @!attribute output
      #   What the job printed.
      #   @return [String]
      # @!attribute files
      #   The files written (or, on a dry run, to be written): each `{"action", "path"}`.
      #   @return [Array<Hash>]
      # @!attribute dry
      #   Whether nothing was written.
      #   @return [Boolean]
      # @!attribute ok
      #   Whether the job ended well.
      #   @return [Boolean]
      # @!attribute conflicts
      #   The files a real run would refuse over, on a dry run.
      #   @return [Array<String>]
      Outcome = Struct.new(:line, :output, :files, :dry, :ok, :conflicts, keyword_init: true)

      # Folders a run's receipt does not read: nothing a job is for lives there.
      PRUNED = %w[.git tmp log node_modules storage coverage .bundle vendor/bundle public/assets].freeze
      # A line a generator prints for one action: the status, right-aligned, and what it was done to.
      STATUS = /\A\s*(?<action>[a-z_]+)\s{2}(?<target>\S.*)\z/
      # The statuses that mean a file is written.
      WRITES = %w[create force update gsub append prepend insert inject remove].freeze
      # A line a task prints on a dry run (Poetry::Ui::DryRun.line), after its own name.
      WOULD = /\bwould (?<action>create|update) (?<path>\S+)/
      # Answers for every question a generator's dry pass could ask: no.
      NO = "n\n" * 500

      module_function

      # Runs a generator.
      #
      # @param root [String, Pathname] the app root
      # @param words [Array<String>] the generator and its arguments (`poetry:add button`)
      # @param dry [Boolean] name the files and write none
      # @param force [Boolean] overwrite a file the app changed
      # @return [Outcome]
      # @raise [Conflict] when a real run would overwrite a changed file and `force` is off
      # @raise [Failed] when the generator cannot run or stops
      def generate(root, words, dry: false, force: false)
        typed = "bin/rails g #{words.join(" ")}"
        # The plan is made as the run will be: told --force, a generator
        # names a file it would overwrite as written, never as a conflict.
        planned, _status = rails(root, ["g", *words, "--pretend", *("--force" if force)], typed, stdin: NO)
        actions = statuses(planned)
        conflicts = actions.filter_map { |action, path| path if action == "conflict" }
        if dry
          return Outcome.new(line: typed, output: planned, files: written(actions), dry: true, ok: true,
                             conflicts: conflicts)
        end
        # Told to force, the run goes ahead: a conflict a forced plan still
        # names is one --force does not settle, and the generator says so.
        raise Conflict, conflicts if conflicts.any? && !force

        # The run itself: told --force where that was asked, and otherwise
        # the same "no" to any question, so a file that came to differ
        # since the dry pass is kept, never overwritten and never asked about.
        receipt(root, typed) { rails(root, ["g", *words, *("--force" if force)], typed, stdin: NO) }
      end

      # Runs rake tasks, one after another.
      #
      # @param root [String, Pathname] the app root
      # @param tasks [Array<String>] the tasks, with their arguments (`poetry:rename[app/views/**/*.erb]`)
      # @param dry [Boolean] name the files and write none (`DRY_RUN=1`)
      # @param env [Hash{String => String}] switches the tasks read
      # @param changes [Regexp, nil] how a dry run of this task names a file
      #   it would change, where it is not {WOULD}; the path is its first group
      # @return [Outcome]
      # @raise [Failed] when a task cannot run or stops
      def rake(root, tasks, dry: false, env: {}, changes: nil)
        typed = tasks.map { |task| "bin/rails #{task}" }.join(" && ")
        return receipt(root, typed) { run_tasks(root, tasks, env, typed) } unless dry

        output, = run_tasks(root, tasks, env.merge(DryRun::SWITCH => "1"), typed)
        files = output.lines.filter_map do |line|
          found = line.match(WOULD)
          next { "action" => found[:action], "path" => found[:path] } if found

          { "action" => "update", "path" => line[changes, 1] } if changes && line.match?(changes)
        end
        Outcome.new(line: typed, output: output, files: files.uniq, dry: true, ok: true, conflicts: [])
      end

      # Runs something that only reads (a verdict, a report on the screen):
      # its output, and whether it ended well.
      #
      # @param root [String, Pathname] the app root
      # @param words [Array<String>] what to hand `bin/rails`
      # @param env [Hash{String => String}] switches the job reads
      # @return [Outcome]
      def read(root, words, env: {})
        typed = "bin/rails #{words.join(" ")}"
        output, status = rails(root, words, typed, env: env, stdin: "", stop: false)
        Outcome.new(line: typed, output: output, files: [], dry: false, ok: status.success?, conflicts: [])
      end

      # The tasks in order, their output joined. A task that stops ends the run.
      def run_tasks(root, tasks, env, typed)
        tasks.map { |task| rails(root, [task], typed, env: env, stdin: "").first }.join
      end

      # One run of the app's `bin/rails`: its output and how it ended.
      def rails(root, words, typed, env: {}, stdin: "", stop: true)
        launcher = Pathname.new(root).join("bin/rails")
        raise Failed, "#{typed} needs the app's own bin/rails, and #{root} has none" unless launcher.file?

        output, status = Open3.capture2e(env, "bin/rails", *words, stdin_data: stdin, chdir: root.to_s)
        return [output, status] if status.success? || !stop

        raise Failed.new("#{typed} stopped (exit #{status.exitstatus}): #{output.lines.last(4).join.strip}",
                         output: output)
      end

      # A real run with its receipt: the files that differ after it.
      def receipt(root, typed)
        before = snapshot(root)
        output, = yield
        Outcome.new(line: typed, output: output, files: changed(before, snapshot(root)), dry: false, ok: true,
                    conflicts: [])
      rescue Failed => e
        raise Failed.new(e.message, output: e.output, files: changed(before, snapshot(root)))
      end

      # Each action a generator printed, with the path it was done to.
      def statuses(output)
        output.lines.filter_map do |line|
          found = line.chomp.match(STATUS) or next
          [found[:action], found[:target].split(/\s/, 2).first]
        end
      end

      # The files a generator's printed actions write, once each.
      def written(actions)
        writes = actions.filter_map { |action, path| [action, path] if WRITES.include?(action) }
        writes.uniq { |_action, path| path }.map do |action, path|
          { "action" => %w[create remove].include?(action) ? action : "update", "path" => path }
        end
      end

      # Every file of the app with a digest of what it holds.
      def snapshot(root)
        root = Pathname.new(root)
        files = {}
        walk = lambda do |folder|
          folder.children.each do |child|
            relative = child.relative_path_from(root).to_s
            next if PRUNED.include?(relative) || child.symlink?

            child.directory? ? walk.call(child) : files[relative] = Digest::SHA256.file(child).hexdigest
          end
        end
        walk.call(root)
        files
      end

      # What differs between two snapshots, as a receipt.
      def changed(before, after)
        paths = (before.keys | after.keys).sort
        paths.filter_map do |path|
          next if before[path] == after[path]

          action = if before[path].nil? then "create"
                   elsif after[path].nil? then "remove"
                   else "update"
                   end
          { "action" => action, "path" => path }
        end
      end
    end
  end
end
