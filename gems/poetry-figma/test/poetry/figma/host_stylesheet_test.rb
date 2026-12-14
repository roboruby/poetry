# frozen_string_literal: true

require "test_helper"
require "pathname"
require "tmpdir"

# The stylesheet an app's library is captured with (HostStylesheet): the app's Tailwind entry compiled again with the
# previews as sources, from the app's root, an app with no entry or an entry Tailwind refuses, and the previews
# poetry-ui has. tailwindcss-ruby and poetry-ui are not in the gem's bundle: a stand-in on the load path names a
# Tailwind that writes what it was given after the folder it ran in, and a Poetry::Ui stands in for one test.
class HostStylesheetTest < Minitest::Test
  STAND_IN = File.join(FigmaFixtures::FIXTURES, "tailwindcss_stand_in")
  $LOAD_PATH.unshift(STAND_IN) unless $LOAD_PATH.include?(STAND_IN)

  STYLES = Poetry::Figma::HostStylesheet

  def in_app
    Dir.mktmpdir("poetry-figma-app") do |root|
      root = File.realpath(root)
      FileUtils.mkdir_p(File.join(root, "app/assets/tailwind"))
      File.write(File.join(root, STYLES::ENTRY), %(@import "tailwindcss";\n))
      yield root
    end
  end

  def test_compiles_the_apps_entry_with_the_previews_from_the_apps_root
    in_app do |root|
      css = STYLES.compile(root, sources: ["/gems/ui/button/preview.rb"])

      assert_equal "/* compiled in #{root} */\n@import \"#{root}/#{STYLES::ENTRY}\";\n" \
                   "@source \"/gems/ui/button/preview.rb\";\n", css
    end
  end

  def test_an_entry_tailwind_refuses_stops_with_its_last_lines
    in_app do |root|
      error = assert_raises(RuntimeError) { STYLES.compile(Pathname(root), sources: ["/gems/ui/fail.rb"]) }

      assert_equal "Tailwind could not compile app/assets/tailwind/application.css: two\nthree\nfour", error.message
    end
  end

  def test_an_app_with_no_tailwind_entry_is_refused_by_name
    Dir.mktmpdir("poetry-figma-app") do |root|
      error = assert_raises(RuntimeError) { STYLES.compile(root, sources: []) }

      assert_equal "app/assets/tailwind/application.css is not in #{root}: the capture compiles the app's Tailwind " \
                   "entry", error.message
    end
  end

  def test_the_previews_are_poetry_uis_previews_preview_templates_and_block_templates_in_order
    Dir.mktmpdir("poetry-ui") do |ui|
      files = %w[app/components/button/preview.rb app/components/card/preview.rb app/components/card/component.rb
                 app/components/card/card_preview.html.erb app/components/card/card.html.erb
                 lib/generators/poetry/block/templates/hero.html.erb lib/generators/poetry/block/templates/hero.rb]
      files.each do |file|
        FileUtils.mkdir_p(File.dirname(File.join(ui, file)))
        File.write(File.join(ui, file), "")
      end
      sources = with_ui(Pathname(ui)) { STYLES.preview_sources }

      assert_equal(%w[app/components/button/preview.rb app/components/card/card_preview.html.erb
                      app/components/card/preview.rb lib/generators/poetry/block/templates/hero.html.erb]
                     .map { File.join(ui, it) }, sources)
    end
  end

  # The block runs with a Poetry::Ui whose root is +root+.
  def with_ui(root)
    flunk "Poetry::Ui is already loaded" if Poetry.const_defined?(:Ui, false)
    ui = Module.new
    ui.define_singleton_method(:root) { root }
    Poetry.const_set(:Ui, ui)
    yield
  ensure
    Poetry.send(:remove_const, :Ui) if ui && Poetry.const_defined?(:Ui, false) && Poetry.const_get(:Ui, false) == ui
  end
end
