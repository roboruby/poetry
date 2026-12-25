require "test_helper"

# The search index feeds the command palette, which takes each address
# once: a second entry with the same address raises on every page the
# palette renders on. The writer refuses such an index, and the committed
# one is held to the same rule so the cause is named here, not by every
# other test at once.
class SearchIndexTest < ActiveSupport::TestCase
  # A build renders the pages, whose meta helper keeps the catalog's path
  # index; read under a stubbed DocsCatalog.all it holds one page. Drop it,
  # so the tests after this one read the real catalog.
  teardown { Poetry::Docs::DocsCatalog.instance_variable_set(:@by_path, nil) }

  test "an index that holds an address twice is refused, and the address named" do
    entries = [ { "path" => "/components/composer" }, { "path" => "/components/composer#prompts" },
                { "path" => "/components/composer#prompts" } ]

    error = assert_raises(ArgumentError) { Poetry::Docs::SearchIndex.refuse_shared_addresses!(entries) }

    assert_includes error.message, "/components/composer#prompts"
    assert_includes error.message, "rename one"
    assert_nil Poetry::Docs::SearchIndex.refuse_shared_addresses!(entries.uniq)
  end

  test "the committed index holds each address once" do
    shared = Poetry::Docs::SearchIndex.entries.map { |entry| entry["path"] }.tally.select { |_, count| count > 1 }.keys

    assert_empty shared, "two entries share an address - a section id and an example name on one page, most often"
  end

  test "addresses are compared alone, whatever else two entries say" do
    entries = [ { "title" => "Prompts", "path" => "/components/composer#prompts" },
                { "title" => "Prompt examples", "path" => "/components/composer#prompts" } ]

    assert_raises(ArgumentError) { Poetry::Docs::SearchIndex.refuse_shared_addresses!(entries) }
  end

  test "the index is each page, then its headings, the engine's own anchors left out" do
    installation = Poetry::Docs::DocsCatalog.all.find { |entry| entry.path == "/installation" }

    entries = with_stub(Poetry::Docs::DocsCatalog, :all, -> { [ installation ] }) { Poetry::Docs::SearchIndex.build }

    assert_equal({ "title" => "Installation", "page" => "Installation", "section" => "docs", "path" => "/installation" }, entries.first)
    assert_equal({ "title" => "Prompts to try", "page" => "Installation", "section" => "docs", "path" => "/installation#prompts-to-try" },
                 entries.find { |entry| entry["path"].end_with?("#prompts-to-try") })
    assert_includes entries.map { |entry| entry["path"] }, "/installation#install"
    assert_empty entries.select { |entry| entry["path"].include?("#poetry-") }
  end

  test "a page that does not answer stops the index" do
    gone = Poetry::Docs::DocsCatalog::Entry.new(slug: "gone", title: "Gone", section: "docs")

    error = with_stub(Poetry::Docs::DocsCatalog, :all, -> { [ gone ] }) { assert_raises(RuntimeError) { Poetry::Docs::SearchIndex.build } }

    assert_equal "search index: /gone returned 404", error.message
  end

  test "writing stores the index, refusing one that holds an address twice, and says how many entries it holds" do
    installation = Poetry::Docs::DocsCatalog.all.find { |entry| entry.path == "/installation" }

    Dir.mktmpdir do |dir|
      copy = Pathname(dir).join("search-index.json")
      with_path(copy) do
        count = with_stub(Poetry::Docs::DocsCatalog, :all, -> { [ installation ] }) { Poetry::Docs::SearchIndex.write! }

        assert_equal JSON.parse(copy.read).size, count
        assert copy.read.start_with?("[\n  {\n    \"title\": \"Installation\"")
        assert copy.read.end_with?("}\n]\n")

        copy.delete
        with_stub(Poetry::Docs::DocsCatalog, :all, -> { [ installation, installation ] }) do
          assert_raises(ArgumentError) { Poetry::Docs::SearchIndex.write! }
        end
        refute_predicate copy, :exist?
      end
    end
  end

  test "the index and its digest read the committed file, and say none where it is missing" do
    Dir.mktmpdir do |dir|
      copy = Pathname(dir).join("search-index.json")
      copy.write(JSON.generate([ { "title" => "A", "path" => "/a" }, { "title" => "B", "path" => "/a#b" } ]))

      with_path(copy) do
        assert_equal Digest::SHA256.file(copy).hexdigest[0, 16], Poetry::Docs::SearchIndex.digest
        assert_equal [ { "title" => "B", "path" => "/a#b" } ], Poetry::Docs::SearchIndex.headings
      end
      with_path(Pathname(dir).join("missing.json")) do
        assert_equal [ "none", [] ], [ Poetry::Docs::SearchIndex.digest, Poetry::Docs::SearchIndex.entries ]
      end
    end
  end

  test "the Reference address's version is the same for the same index and Poetry, and another when either changes" do
    Dir.mktmpdir do |dir|
      copy = Pathname(dir).join("search-index.json")
      copy.write(JSON.generate([ { "title" => "A", "path" => "/a" } ]))
      version = version_under(copy)

      assert_match(/\A\h{16}\z/, version)
      assert_equal version, version_under(copy)
      refute_equal version, with_poetry_version("#{Poetry::Ui::VERSION}.1") { version_under(copy) }

      copy.write(JSON.generate([ { "title" => "B", "path" => "/b" } ]))

      refute_equal version, version_under(copy)
    end
  end

  private

  # The committed file, swapped for one of the test's own, read afresh. The
  # version goes with the rest: a page rendered under the swapped file asks
  # for it, and would leave that file's version to every later test.
  def with_path(file)
    index = Poetry::Docs::SearchIndex
    kept = [ index::PATH, index.instance_variable_get(:@digest), index.instance_variable_get(:@entries),
             index.instance_variable_get(:@reference_version) ]
    swap(file, nil, nil, nil)
    yield
  ensure
    swap(*kept)
  end

  def swap(file, digest, entries, reference_version)
    index = Poetry::Docs::SearchIndex
    index.send(:remove_const, :PATH)
    index.const_set(:PATH, file)
    index.instance_variable_set(:@digest, digest)
    index.instance_variable_set(:@entries, entries)
    index.instance_variable_set(:@reference_version, reference_version)
  end

  # The version a caller gets while the index is the file given.
  def version_under(file)
    with_path(file) { Poetry::Docs::SearchIndex.reference_version }
  end

  # Poetry's version, swapped for another while the block runs.
  def with_poetry_version(version)
    kept = Poetry::Ui::VERSION
    Poetry::Ui.send(:remove_const, :VERSION)
    Poetry::Ui.const_set(:VERSION, version)
    yield
  ensure
    Poetry::Ui.send(:remove_const, :VERSION)
    Poetry::Ui.const_set(:VERSION, kept)
  end

  # minitest 6 no longer bundles minitest/mock; swapping the singleton
  # method directly keeps the stub dependency-free.
  def with_stub(mod, name, replacement)
    original = mod.method(name)
    mod.define_singleton_method(name, replacement)
    yield
  ensure
    mod.define_singleton_method(name, original)
  end
end
