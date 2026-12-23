# frozen_string_literal: true

require "digest"
require_relative "git"
require_relative "reach"

module Gate
  # What the working tree holds, file by file: every tracked file as the
  # index has it, and each file that differs from the index, is gone or is
  # new and not ignored, read from disk. One listing of the index and one
  # of what differs, so a gem with thousands of files costs no more than
  # the few of them that changed.
  #
  # A file read from disk is named as git would name it once added (the id
  # of its blob), so the same content has the same digest before a commit
  # and after it.
  class Content
    # The digests a pass is remembered for: the whole tree's, that of the
    # files which reach every unit, and each gem's (its folder, and what
    # its chain reads outside it).
    Digests = Struct.new(:whole, :shared, :gems)

    # @param root [String] the checkout
    # @return [Content]
    def self.read(root)
      entries = indexed(root)
      Git.paths(root, "ls-files", "-z", "--modified", "--deleted", "--others", "--exclude-standard").uniq.each do |path|
        entry = on_disk(File.join(root, path))
        entry ? entries[path] = entry : entries.delete(path)
      end
      new(entries)
    end

    # @param root [String]
    # @return [Hash{String => String}] each tracked path to its mode and blob in the index
    def self.indexed(root)
      Git.paths(root, "ls-files", "-z", "--stage").to_h do |line|
        entry, path = line.split("\t", 2)
        [path, entry.split.first(2).join(" ")]
      end
    end

    # @param file [String]
    # @return [String, nil] the mode and blob git would give the file, nil when there is none
    def self.on_disk(file)
      stat = File.lstat(file)
      return "120000 #{blob(File.readlink(file))}" if stat.symlink?

      "#{stat.mode.anybits?(0o100) ? "100755" : "100644"} #{blob(File.binread(file))}" if stat.file?
    rescue Errno::ENOENT
      nil
    end

    # @param bytes [String]
    # @return [String] the id git gives a blob of those bytes
    def self.blob(bytes) = Digest::SHA1.hexdigest("blob #{bytes.bytesize}\0#{bytes}")

    # @param entries [Hash{String => String}] each path to its mode and blob
    def initialize(entries)
      @entries = entries.sort
    end

    # @return [Array<String>] the paths, sorted
    def paths = @entries.map(&:first)

    # @param family [Family]
    # @return [Digests]
    def digests(family)
      whole, shared = Array.new(2) { Digest::SHA256.new }
      gems = Hash.new { |hash, gem| hash[gem] = Digest::SHA256.new }
      @entries.each do |path, entry|
        [whole, *parts(family.owners(path), path, gems, shared)].each { |digest| digest << "#{path}\0#{entry}\n" }
      end
      Digests.new(whole.hexdigest, shared.hexdigest, gems.transform_values(&:hexdigest))
    end

    private

    # @return [Array<Digest::SHA256>] the digests a path is part of besides the whole tree's: those of the
    #   gems that read it, or the shared one when it reaches every unit
    def parts(owners, path, gems, shared)
      return owners.map { |gem| gems[gem] } unless owners.empty?

      Reach.root_only?(path) ? [] : [shared]
    end
  end
end
