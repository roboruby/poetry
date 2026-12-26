# frozen_string_literal: true

require "yaml"

module Mutation
  # A gem's own settings for its mutation runs, in tools/mutation/gems/<gem>.yml.
  # Most gems have none. The file is mutineer's config (its `tests:` map of
  # sources to the tests that may judge them, its `ignore:` entries, each
  # with an id and a reason) and four keys of ours. `guarded` is the files the
  # gem holds at no survivors (bin/mutation <gem> --guarded). `copied` is the
  # files its generators copy into an app: an app's code, which the gem's own
  # process cannot load, so a run of the whole gem leaves them out. `rest: true`
  # on an entry of the map makes it judge only what no other entry names.
  # `floor` is what the guard must hold (floor.rb).
  #
  # The settings live here and not in the gem, so no gem packages them. For a
  # run they are written into the gem's directory as .mutineer.yml, which is
  # where mutineer looks and which git ignores.
  module Settings
    # A gem's settings, as a run uses them.
    Gem = Struct.new(:guarded, :mapped, :copied, :floor)

    module_function

    # @param gem [String]
    # @return [String] where the gem's settings are, when it has any
    def path(gem)
      File.join(__dir__, "gems", "#{gem}.yml")
    end

    # Writes the gem's settings where mutineer reads them, and removes a
    # copy left by an earlier run when the gem has none now. A second
    # judgement of a run's survivors (alone.rb) gives ignore entries of its
    # own, which take the place of the gem's.
    #
    # @param gem [String]
    # @param dir [String] the gem's directory in the tree of the run
    # @param ignore [Array<Hash>, nil] ignore entries in the place of the gem's
    # @return [Gem]
    def install(gem, dir, ignore: nil)
      own = read(gem)
      own["ignore"] = ignore if ignore
      guarded, copied, floor = ours!(own)
      spell_out_the_rest(Array(own["tests"]), dir)
      target = File.join(dir, ".mutineer.yml")
      own.empty? ? FileUtils.rm_f(target) : File.write(target, YAML.dump(own))
      Gem.new(guarded, own.key?("tests"), copied, floor)
    end

    # Takes our own keys out of a gem's settings, which leaves mutineer's.
    #
    # @param own [Hash] changed in place
    # @return [Array(Array<String>, Array<String>, Hash)] the guarded files, the copied ones and the floor
    def ours!(own) = [Array(own.delete("guarded")), Array(own.delete("copied")), own.delete("floor")]

    # @param gem [String]
    # @param sources [Array<String>] files, from the gem's directory
    # @return [Array<String>] the ones no entry of the gem's map names, or none where the gem has no map
    def unmapped(gem, sources)
      globs = Array(read(gem)["tests"]).flat_map { |entry| Array(entry["sources"]) }
      return [] if globs.empty?

      sources.reject { |source| globs.any? { |glob| File.fnmatch?(glob, source, File::FNM_PATHNAME | File::FNM_EXTGLOB) } }
    end

    # @return [Hash{String => Array<String>}] the guarded files of each gem that holds some
    def guarded
      held = Dir.glob(path("*")).to_h { |file| [File.basename(file, ".yml"), YAML.safe_load_file(file)["guarded"]] }
      held.compact.transform_values { |files| Array(files) }.reject { |_gem, files| files.empty? }
    end

    # @param gem [String]
    # @return [Hash] the gem's settings as they are written, or none
    def read(gem)
      File.exist?(path(gem)) ? YAML.safe_load_file(path(gem)) : {}
    end

    # mutineer joins the tests of every entry a source matches, so a wide
    # entry beside a narrow one adds its tests to the narrow one's. An entry
    # marked `rest: true` is written out file by file, without the files the
    # other entries match.
    #
    # @param entries [Array<Hash>] the `tests:` map, changed in place
    # @param dir [String] the gem's directory in the tree of the run
    # @return [void]
    def spell_out_the_rest(entries, dir)
      rest, named = entries.partition { |entry| entry.delete("rest") }
      taken = named.flat_map { |entry| files(entry, dir) }
      rest.each { |entry| entry["sources"] = files(entry, dir) - taken }
    end

    # @param entry [Hash] one entry of the map
    # @param dir [String]
    # @return [Array<String>] the files its sources match, sorted
    def files(entry, dir)
      Array(entry["sources"]).flat_map { |glob| Dir.glob(glob, base: dir) }.sort
    end
  end
end
