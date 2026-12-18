require "test_helper"

# The skill tarball (Poetry::Docs::SkillArchive.build): a gzipped ustar
# archive, built the same way every time, that tar reads.
class SkillArchiveTest < ActiveSupport::TestCase
  Archive = Poetry::Docs::SkillArchive

  test "each file is a member in path order, its header ustar's, its content padded to a block, and two empty blocks end it" do
    tar = Zlib.gunzip(Archive.build({ "references/b.md" => "bee\n", "SKILL.md" => "a" * 600 }))

    assert_equal 512 + 1024 + 512 + 512 + 1024, tar.bytesize
    assert_member tar[0, 512], "SKILL.md", 600
    assert_equal "a" * 600, tar[512, 600]
    assert_equal "\0" * 424, tar[1112, 424]
    assert_member tar[1536, 512], "references/b.md", 4
    assert_equal "bee\n", tar[2048, 4]
    assert_equal "\0" * 1024, tar[-1024..]
  end

  test "the same files make the same bytes, and the digest names them" do
    files = { "SKILL.md" => "same" }

    assert_equal Archive.build(files), Archive.build(files)
    assert_equal "sha256:#{Digest::SHA256.hexdigest("x")}", Archive.digest("x")
  end

  # gzip writes the time it ran into its header unless told one. Two
  # builds in the same second would agree either way, so the header itself
  # is read: bytes 4 to 7, the time, are zero.
  test "the archive's gzip header carries no time, so a build a second later is the same bytes" do
    archive = Archive.build({ "SKILL.md" => "same" })

    assert_equal [ 0x1f, 0x8b ], archive.bytes.first(2), "a gzip stream"
    assert_equal [ 0 ], archive.byteslice(4, 4).unpack("V")
  end

  private

  def assert_member(header, name, size)
    assert_equal name, header[0, 100].delete("\0")
    assert_equal [ "0000644\0", "0000000\0", "0000000\0" ], [ header[100, 8], header[108, 8], header[116, 8] ]
    assert_equal [ format("%011o\0", size), "00000000000\0" ], [ header[124, 12], header[136, 12] ]
    assert_equal [ "0", "\0" * 100, "ustar\0", "00" ], [ header[156], header[157, 100], header[257, 6], header[263, 2] ]
    assert_equal [ "\0" * 64, "0000000\0", "0000000\0", "\0" * 167 ], [ header[265, 64], header[329, 8], header[337, 8], header[345, 167] ]
    summed = header.dup.tap { |copy| copy[148, 8] = " " * 8 }.each_byte.sum

    assert_equal format("%06o\0 ", summed), header[148, 8]
  end
end
