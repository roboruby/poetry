# frozen_string_literal: true

require "test_helper"
require "install_check"

# The install check's own decisions: where the built gems come from, the
# page the app renders, and what makes that page wrong. The run itself
# makes a Rails app and installs a bundle, and is proven by running it
# (rake build install_check).
class InstallCheckTest < Minitest::Test
  Check = Releaser::InstallCheck

  def test_each_built_gem_is_taken_by_name_and_version_from_the_index_alone
    lines = Check.gemfile_lines("/tmp/repo", %w[pkg/poetry-ui-0.2.0.gem pkg/poetry-0.2.0.gem
                                                pkg/poetry-simple_icons-0.2.0.gem])

    assert_equal <<~GEMFILE, lines

      source "file:///tmp/repo" do
        gem "poetry", "0.2.0"
        gem "poetry-simple_icons", "0.2.0"
        gem "poetry-ui", "0.2.0"
      end
    GEMFILE
  end

  def test_a_page_that_answers_with_every_marker_and_every_module_is_right
    assert_empty Check.problems(answer)
  end

  def test_each_thing_wrong_with_the_page_is_said
    wrong = answer("status" => 500, "body" => 'data-component="button"', "missing" => ["application"],
                   "unresolved" => ["@poetry/controllers imports @poetry/controllers/accordion_controller"],
                   "pins" => %w[application], "tokens" => false)

    assert_equal ["answered 500, not 200", 'has no data-component="badge"', 'has no data-component="icon"',
                  "the importmap pins application, and no asset answers it",
                  "@poetry/controllers imports @poetry/controllers/accordion_controller, which the importmap " \
                  "does not pin",
                  "pins nothing of poetry's", "its stylesheet holds no poetry token (--primary)"],
                 Check.problems(wrong)
  end

  def test_the_page_is_the_root_of_the_app
    Dir.mktmpdir do |app|
      FileUtils.mkdir_p(File.join(app, "app/controllers"))
      FileUtils.mkdir_p(File.join(app, "config"))
      File.write(File.join(app, "config/routes.rb"), "Rails.application.routes.draw do\n  get \"up\" => \"x#y\"\nend\n")
      Check.write_page(app)

      assert_equal "Rails.application.routes.draw do\n  get \"up\" => \"x#y\"\n  root \"pages#show\"\nend\n",
                   File.read(File.join(app, "config/routes.rb"))
      assert_equal Check::PAGE, File.read(File.join(app, "app/views/pages/show.html.erb"))
    end
  end

  def test_a_folder_to_keep_must_be_new_or_empty
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "note"), "x")

      error = assert_raises(Releaser::Error) { Check.within(dir) { flunk "ran in a folder with something in it" } }
      assert_equal "#{dir} is not empty - name a new folder to keep the app in", error.message
      assert_equal File.join(dir, "new"), Check.within(File.join(dir, "new")) { |kept| kept }
    end
  end

  def test_with_no_built_gems_nothing_runs
    error = assert_raises(Releaser::Error) { Check.run([]) }

    assert_equal "no built gems - run rake build first", error.message
  end

  def test_a_failed_step_says_its_command_and_how_it_ended
    log = StringIO.new
    error = assert_raises(Releaser::Error) do
      Check.step(log, "a step", [RbConfig.ruby, "-e", "puts :said; exit 3"], chdir: Dir.pwd)
    end

    assert_equal "install check: a step\n", log.string
    assert_match(/\Aa step failed: .* -e puts :said; exit 3\nsaid\n\z/, error.message)
  end

  private

  def answer(overrides = {})
    { "status" => 200, "body" => Check::MARKERS.join, "missing" => [], "unresolved" => [],
      "pins" => %w[application @poetry/controllers], "tokens" => true }.merge(overrides)
  end
end
