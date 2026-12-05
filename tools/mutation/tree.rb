# frozen_string_literal: true

module Mutation
  # The tree a run happens in: a clone of this repository at HEAD, with the
  # files git ignores that a run needs (each bundle's lockfile, the
  # installed JavaScript packages) brought over.
  module Tree
    module_function

    # @param gem [String] the gem about to be run, for the warning about work not yet committed
    # @return [String] the tree's root
    def prepare(gem)
      dir = ENV.fetch("POETRY_MUTATION_TREE") { File.join(Dir.tmpdir, "poetry-mutation") }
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
