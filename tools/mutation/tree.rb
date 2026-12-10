# frozen_string_literal: true

require "digest"

module Mutation
  # The tree a run happens in: a clone of this repository at HEAD, with the
  # files git ignores that a run needs (each bundle's lockfile, the
  # installed JavaScript packages) brought over.
  #
  # Each checkout has a tree of its own, named for the checkout's path, so
  # runs from two worktrees never fetch and check out commits in one clone.
  # POETRY_MUTATION_TREE names another. A run holds its tree while it uses
  # it (hold), and a second run into a tree that is held stops at once.
  module Tree
    # A second run into a tree a run holds.
    class Busy < StandardError; end

    module_function

    # @return [String] the tree runs from this checkout use
    def path
      ENV.fetch("POETRY_MUTATION_TREE") { default(ROOT) }
    end

    # @param root [String] a checkout's root
    # @return [String] the tree of that checkout, under the system's temporary folder
    def default(root)
      File.join(Dir.tmpdir, "poetry-mutation-#{Digest::SHA256.hexdigest(root)[0, 8]}")
    end

    # Runs the block holding the tree of the run, unless the run is in place,
    # which takes no lock.
    #
    # @param request [Request]
    # @param command [String] the command line, for a run that finds the tree held
    # @return [Integer] the block's exit status, 2 when another process holds the tree
    def occupy(request, command, &)
      request.here ? yield : hold(command, &)
    rescue Busy => e
      Mutation.fail_with(e.message)
    end

    # Runs the block holding the tree: an exclusive flock on a file beside it,
    # which names this process and its command. The lock goes with the
    # process, however it ends. A run inside a run of the same process (each
    # gem of `bin/mutation --since REF`) is already holding it.
    #
    # @param command [String] what is running, for a run that finds the tree held
    # @return [Object] what the block returns
    # @raise [Busy] when another process holds the tree
    def hold(command, &)
      dir = path
      return yield if holding.include?(dir)

      FileUtils.mkdir_p(File.dirname(dir))
      File.open("#{dir}.lock", File::RDWR | File::CREAT, 0o644) do |lock|
        raise Busy, busy(dir, lock.read, command) unless lock.flock(File::LOCK_EX | File::LOCK_NB)

        claim(lock, command)
        held(dir, &)
      end
    end

    # @return [Array<String>] the trees this process holds
    def holding
      @holding ||= []
    end

    # @param dir [String]
    # @return [Object] what the block returns, with the tree counted as held meanwhile
    def held(dir)
      holding << dir
      yield
    ensure
      holding.delete(dir)
    end

    # Writes this process and its command into the lock, for a run that finds it held.
    #
    # @param lock [File]
    # @param command [String]
    # @return [void]
    def claim(lock, command)
      lock.truncate(0)
      lock.rewind
      lock.write("#{Process.pid}\n#{Time.now.strftime("%F %T")}\n#{command}\n")
      lock.flush
    end

    # @param dir [String] the tree
    # @param holder [String] what the lock says of the run that holds it
    # @param command [String] the run that was refused
    # @return [String] what the refused run says: who holds the tree, and how to run beside it
    def busy(dir, holder, command)
      pid, since, held_by = holder.lines.map(&:chomp)
      who = pid ? "process #{pid} (#{held_by}, since #{since})" : "another process"
      "[poetry] the tree #{dir} is held by #{who}: a second run there would check out its commit " \
        "under that one's.\n[poetry] wait for it, or run beside it in a tree of your own: " \
        "POETRY_MUTATION_TREE=#{dir}-2 #{command}"
    end

    # @param gem [String] the gem about to be run, for the warning about work not yet committed
    # @return [String] the tree's root
    def prepare(gem)
      dir = path
      head = `git -C #{ROOT} rev-parse HEAD`.strip
      File.directory?(File.join(dir, ".git")) ? git(dir, "fetch", "--quiet", "origin") : clone(dir)
      git(dir, "checkout", "--quiet", "--detach", head)
      carry_ignored(dir)
      pending = `git -C #{ROOT} status --porcelain -- gems/#{gem}`.empty?
      warn "[poetry] the run is of #{head[0, 8]}, in #{dir}"
      warn "[poetry] changes to #{gem} not yet committed are not in it" unless pending
      dir
    end

    # @param dir [String]
    # @return [void]
    def clone(dir)
      system("git", "clone", "--quiet", "--no-checkout", ROOT, dir, exception: true)
      File.write(File.join(dir, ".git", "info", "exclude"), "node_modules\n", mode: "a")
    end

    # @param dir [String]
    # @return [void]
    def carry_ignored(dir)
      Dir.glob("{Gemfile.lock,gems/*/Gemfile.lock}", base: ROOT).each do |lock|
        FileUtils.cp(File.join(ROOT, lock), File.join(dir, lock))
      end
      Dir.glob("gems/*/node_modules", base: ROOT).each do |packages|
        File.symlink(File.join(ROOT, packages), File.join(dir, packages)) unless File.exist?(File.join(dir, packages))
      end
    end

    # Runs the block and names the gems its run took out of the gem's lock,
    # with the lock put back as it was when there are any. A test that
    # starts Bundler under the run's bundle makes it write the lock again,
    # for whatever Gemfile that test stood in; every mutant judged after
    # that by a test that starts a process of the bundle reads as killed,
    # because nothing loads. Bundler writing the tree's own paths into the
    # lock takes no gem out, and is left alone.
    #
    # @param dir [String] the gem's directory in the tree of the run
    # @return [Array<String>] the gems the lock held before and not after
    def lock_lost(dir)
      path = File.join(dir, "Gemfile.lock")
      before = File.exist?(path) ? File.read(path) : ""
      yield
      lost = locked(before) - locked(File.exist?(path) ? File.read(path) : "")
      File.write(path, before) if lost.any?
      lost
    end

    # @param lock [String] a lock's text
    # @return [Array<String>] the gems it names
    def locked(lock)
      lock.scan(/^    (\S+) \(/).flatten.uniq
    end

    # @param dir [String]
    # @return [void]
    def git(dir, *)
      system("git", "-C", dir, *, exception: true)
    end
  end
end
