# frozen_string_literal: true

module Mutation
  # mutineer's own coverage cache, inside the gem's directory. A guard keeps
  # one of its own (Narrow::GUARD, Narrow::NARROWED), so a run of changed
  # lines does not take the place of the whole guard's map.
  CACHE = ".mutineer"

  # What one command line asks for.
  Request = Struct.new(:gem, :sources, :since, :guarded, :here, :extra, :narrow) do
    # @param argv [Array<String>] the gem and its sources, the flags, then `--` and mutineer's own
    # @return [Request]
    def self.parse(argv)
      split = argv.index("--") || argv.size
      words = argv.first(split)
      ref, narrow = %w[--since --narrow].map { |flag| taken(words, flag) }
      guarded, here = %w[--guarded --here].map { |flag| !words.delete(flag).nil? }
      new(words.first, words.drop(1), ref, guarded, here, argv.drop(split + 1), narrow)
    end

    # @param words [Array<String>] changed in place: the flag and its value are taken out
    # @param flag [String]
    # @return [String, nil] the flag's value, when it was given
    def self.taken(words, flag)
      at = words.index(flag)
      words.slice!(at, 2).last if at
    end

    # @return [Boolean] whether a survivor fails the run
    def held? = guarded || !since.nil?

    # @return [String] the run's coverage cache inside the gem's directory: the one its flags name, a
    #   guard's own, or mutineer's default
    def cache
      given = extra.each_cons(2).filter_map { |flag, value| value if flag == "--cache-dir" }
      given += extra.filter_map { |flag| flag[/\A--cache-dir=(.+)\z/, 1] }
      return given.last if given.any?
      return CACHE unless guarded

      narrow ? Narrow::NARROWED : Narrow::GUARD
    end

    # @return [Array<String>] the flag naming a guard's own cache, unless the run's flags name one
    def cache_flags
      return [] if cache == CACHE || extra.any? { |flag| flag.start_with?("--cache-dir") }

      ["--cache-dir", cache]
    end
  end
end
