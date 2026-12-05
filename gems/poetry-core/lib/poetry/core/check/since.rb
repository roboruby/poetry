# frozen_string_literal: true

require "open3"
require "pathname"
require "tmpdir"
require "fileutils"

module Poetry
  module Core
    module Check
      # A check's findings set against an earlier revision of the same
      # files: which warnings were there already, and which files changed.
      #
      # A warning is advice, and a template can carry a deliberate one for
      # years. Whoever edits that template, a person or an agent, is told
      # of it again on every run, and a report that repeats what nobody
      # means to change is a report that stops being read. Held against
      # the revision, a run can list what the edit brought in and count
      # the rest. Errors are never set aside: an error raises or
      # misrenders, whoever wrote it.
      #
      # A warning is known when the earlier file held one with the same
      # rule and message; lines are not compared, since they move as a
      # file is edited. The match is counted, so a third raw colour beside
      # two that were there is one new warning.
      #
      # Outside a git repository, and for a file the revision does not
      # have, nothing is known and everything is changed.
      #
      # @example Mark what was there at the last commit
      #   since = Since.new(root: Rails.root)
      #   since.earlier(paths) { |root, files| since.mark(findings, runner.run(files, root: root)) }
      #   findings.reject(&:known)
      #
      # @api private
      class Since
        # A revision git can read as one argument and never as an option.
        REVISION = %r{\A[\w.@^~/{}][\w.@^~/{}-]*\z}

        # The revision the findings are set against.
        #
        # @return [String]
        attr_reader :revision

        # A reading of an app's files against one revision.
        #
        # @param root [String, Pathname] the app root, inside the repository
        # @param revision [String] the revision to set the files against
        # @raise [ArgumentError] for a revision that is not one
        def initialize(root:, revision: "HEAD")
          @root = Pathname.new(root).expand_path
          @revision = revision.to_s.strip
          return if @revision.match?(REVISION)

          raise ArgumentError, "#{revision.inspect} is not a git revision (HEAD, main, origin/main, a1b2c3d)"
        end

        # The files among these that changed since the revision, or that
        # git does not track yet. Every file, outside a repository.
        #
        # @param paths [Array<String>] absolute paths under the root
        # @return [Array<String>] the changed ones, in the order given
        def changed(paths)
          diff = git("diff", "--name-only", "--relative", @revision)
          untracked = git("ls-files", "--others", "--exclude-standard")
          return paths if diff.nil? || untracked.nil?

          names = (diff + untracked).to_set
          paths.select { |path| names.include?(relative(path)) }
        end

        # The files as they were at the revision, written under a directory
        # of their own at the same paths, so the same runner reads them the
        # same way (a mailer's template is still a mailer's). A file the
        # revision does not have is left out.
        #
        # @param paths [Array<String>] absolute paths under the root
        # @yieldparam root [Pathname] the directory holding the earlier files
        # @yieldparam files [Array<String>] the earlier files written, absolute
        # @return [Object] the block's result
        def earlier(paths)
          Dir.mktmpdir("poetry-check-since") do |dir|
            earlier_root = Pathname.new(dir).realpath
            files = paths.filter_map do |path|
              content = show(relative(path)) or next
              target = earlier_root.join(relative(path))
              target.dirname.mkpath
              target.binwrite(content)
              target.to_s
            end
            yield earlier_root, files
          end
        end

        # Marks each warning the earlier findings also hold as known, once
        # for each the earlier file held. Errors are left as they are.
        #
        # @param findings [Array<Finding>] what the files hold now
        # @param earlier [Array<Finding>] what {#earlier}'s files held
        # @param earlier_root [String, Pathname] the directory {#earlier} yielded
        # @return [Array<Finding>] the findings, the known ones marked
        def mark(findings, earlier, earlier_root:)
          held = earlier.reject { |finding| finding.severity == :error }
                        .map { |finding| key(finding, earlier_root) }.tally
          findings.each do |finding|
            next if finding.severity == :error

            match = key(finding, @root)
            next unless held.fetch(match, 0).positive?

            held[match] -= 1
            finding.known = true
          end
        end

        private

        # A warning as it is matched: its file inside the root, its rule
        # and what it says, with the root's own path taken out of the words.
        def key(finding, root)
          file = finding.file.to_s.delete_prefix("#{root}/")
          [file, finding.rule, finding.message.to_s.gsub("#{root}/", "")]
        end

        # A path as git names it from the root.
        def relative(path)
          Pathname.new(path).expand_path.relative_path_from(@root).to_s
        end

        # A file's content at the revision, or nil when it has none.
        def show(file)
          out, status = Open3.capture2("git", "show", "#{@revision}:./#{file}", chdir: @root.to_s, err: File::NULL)
          status.success? ? out : nil
        rescue SystemCallError
          nil
        end

        # A git command's lines, or nil when git is missing or this is not
        # a repository.
        def git(*)
          out, status = Open3.capture2("git", *, chdir: @root.to_s, err: File::NULL)
          status.success? ? out.lines.map(&:chomp).reject(&:empty?) : nil
        rescue SystemCallError
          nil
        end
      end
    end
  end
end
