# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# The Inter the capture renders with (Fonts): every weight's file put in a folder from the release, fetched only
# when one is missing, a download or an archive that fails, and the @font-face rules that serve them. curl and
# unzip are stand-ins on the PATH: the release is not fetched from the network here.
class FontsTest < Minitest::Test
  FONTS = Poetry::Figma::Fonts

  CURL = <<~SH
    #!/bin/sh
    printf '%s\\n' "$*" >> "$(dirname "$0")/calls.log"
    if [ -f "$(dirname "$0")/curl.fail" ]; then exit 22; fi
    out=""; previous=""
    for word in "$@"; do
      if [ "$previous" = "-o" ]; then out="$word"; fi
      previous="$word"
    done
    printf 'zip' > "$out"
  SH

  UNZIP = <<~SH
    #!/bin/sh
    printf 'unzip %s\\n' "$*" >> "$(dirname "$0")/calls.log"
    if [ -f "$(dirname "$0")/unzip.fail" ]; then exit 9; fi
    archive=""; work=""; previous=""
    for word in "$@"; do
      if [ "$previous" = "-q" ]; then archive="$word"; fi
      if [ "$previous" = "-d" ]; then work="$word"; fi
      previous="$word"
    done
    [ -f "$archive" ] || exit 11
    mkdir -p "$work/Inter Web"
    for name in Thin ExtraLight Light Regular Medium SemiBold Bold ExtraBold Black; do
      printf '%s' "$name" > "$work/Inter Web/Inter-$name.woff2"
    done
  SH

  # A folder whose curl and unzip stand in for the real ones, first on the PATH; the fonts go in fonts/ under it.
  def with_release
    saved = ENV.fetch("PATH")
    Dir.mktmpdir("poetry-figma-fonts") do |dir|
      { "curl" => CURL, "unzip" => UNZIP }.each do |name, script|
        File.write(File.join(dir, name), script)
        File.chmod(0o755, File.join(dir, name))
      end
      ENV["PATH"] = "#{dir}#{File::PATH_SEPARATOR}#{saved}"
      yield dir
    end
  ensure
    ENV["PATH"] = saved
  end

  # What curl and unzip were called with, one line each.
  def calls(dir)
    log = File.join(dir, "calls.log")
    File.exist?(log) ? File.readlines(log, chomp: true) : []
  end

  def woff2 = FONTS::WEIGHTS.values.map { "Inter-#{it}.woff2" }.sort

  def test_installs_every_weight_from_the_release_into_a_folder_it_makes
    with_release do |dir|
      fonts = File.join(dir, "fonts", "inter")

      assert_equal fonts, FONTS.install(fonts)
      assert_equal woff2, Dir.children(fonts).sort
      assert_equal "SemiBold", File.read(File.join(fonts, "Inter-SemiBold.woff2"))
      assert_equal "-fsSL -o", calls(dir).first.split[0, 2].join(" ")
      assert calls(dir).first.end_with?(" #{FONTS::ARCHIVE}")
      assert_equal 2, calls(dir).size
    end
  end

  def test_a_folder_with_every_weight_is_not_fetched_again_and_one_missing_a_weight_is
    with_release do |dir|
      fonts = File.join(dir, "fonts")
      FileUtils.mkdir_p(fonts)
      woff2.each { File.write(File.join(fonts, it), "kept") }

      assert_equal fonts, FONTS.install(fonts)
      assert_empty calls(dir)
      File.delete(File.join(fonts, "Inter-Black.woff2"))
      FONTS.install(fonts)

      assert_equal 2, calls(dir).size
      assert_equal "Black", File.read(File.join(fonts, "Inter-Black.woff2"))
    end
  end

  def test_a_download_that_fails_stops_the_install
    with_release do |dir|
      File.write(File.join(dir, "curl.fail"), "")
      fonts = File.join(dir, "fonts")

      assert_raises(RuntimeError) { FONTS.install(fonts) }
      assert_empty Dir.children(fonts)
      assert_equal 1, calls(dir).size
    end
  end

  def test_an_archive_that_does_not_open_stops_the_install
    with_release do |dir|
      File.write(File.join(dir, "unzip.fail"), "")

      assert_raises(RuntimeError) { FONTS.install(File.join(dir, "fonts")) }
    end
  end

  def test_each_weight_is_served_under_the_prefix
    rules = FONTS.css("/pf/fonts").split("\n")

    assert_equal 9, rules.size
    assert_equal '@font-face { font-family: "Inter"; src: url("/pf/fonts/Inter-Thin.woff2") format("woff2"); ' \
                 "font-weight: 100; font-style: normal; }", rules.first
    assert_includes rules.last, %(url("/pf/fonts/Inter-Black.woff2") format("woff2"); font-weight: 900;)
  end
end
