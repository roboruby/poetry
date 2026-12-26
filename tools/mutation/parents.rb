# frozen_string_literal: true

module Mutation
  # The order the boot file (boot.rb) loads a run's sources in. A file that
  # belongs to another, as testing/tree.rb does to testing.rb, may use what
  # the other loads before it: a run that names only testing/tree.rb, or a
  # second judgement of its survivors (alone.rb), would stop on a constant
  # nobody has defined. So a file is loaded after the files it belongs to:
  # the ones named for the folders it stands in.
  module Parents
    module_function

    # @param files [Array<String>] absolute paths of Ruby files
    # @return [Array<String>] the files, each after those it belongs to, the outermost first
    def before(files) = files.flat_map { |file| [*of(file), file] }.uniq

    # @param file [String] an absolute path
    # @return [Array<String>] the files it belongs to that are there, the outermost first
    def of(file)
      folders = File.dirname(file).split("/").drop(1)
      names = folders.each_index.map { |at| "/#{folders.first(at + 1).join("/")}.rb" }
      names.select { |name| File.file?(name) }
    end
  end
end
