# frozen_string_literal: true

require "yaml"

module Mutation
  # A gem's own settings for its mutation runs, in tools/mutation/gems/<gem>.yml.
  # Most gems have none. The file is mutineer's config (its `tests:` map of
  # sources to the tests that may judge them, its `ignore:` entries, each
  # with an id and a reason) and two keys of ours. `guarded` is the files the
  # gem holds at no survivors (bin/mutation <gem> --guarded). `copied` is the
  # files its generators copy into an app: an app's code, which the gem's own
  # process cannot load, so a run of the whole gem leaves them out.
  #
  # The settings live here and not in the gem, so no gem packages them. For a
  # run they are written into the gem's directory as .mutineer.yml, which is
  # where mutineer looks and which git ignores.
  module Settings
    # A gem's settings, as a run uses them.
    Gem = Struct.new(:guarded, :mapped, :copied)

    module_function

    # @param gem [String]
    # @return [String] where the gem's settings are, when it has any
    def path(gem)
      File.join(__dir__, "gems", "#{gem}.yml")
    end

    # Writes the gem's settings where mutineer reads them, and removes a
    # copy left by an earlier run when the gem has none now.
    #
    # @param gem [String]
    # @param dir [String] the gem's directory in the tree of the run
    # @return [Gem]
    def install(gem, dir)
      own = File.exist?(path(gem)) ? YAML.safe_load_file(path(gem)) : {}
      guarded, copied = %w[guarded copied].map { |key| Array(own.delete(key)) }
      target = File.join(dir, ".mutineer.yml")
      own.empty? ? FileUtils.rm_f(target) : File.write(target, YAML.dump(own))
      Gem.new(guarded, own.key?("tests"), copied)
    end
  end
end
