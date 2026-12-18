# frozen_string_literal: true

require "rails/generators"
require_relative "../skills_section"

module Poetry
  # `rails g poetry:skill` - installs or refreshes poetry's agent skills
  # in the app's .claude/skills/ (and in .agents/skills/, where other
  # agents read them, when the app keeps an .agents folder or the run
  # passes --agents-skills):
  #
  #   poetry/           the component-usage skill, GENERATED from the live
  #                     registry (the SKILL.md menu, an index for each
  #                     family, a file for each component and block) -
  #                     re-run this generator after updating poetry gems
  #   poetry-design/    the taste layer (theme / compose / audit / study),
  #                     curated prose riding the DESIGN.md + design-lint rails
  #   poetry-component/ the authoring layer (anatomy / documentation /
  #                     audit) for components the app builds itself
  #
  # poetry:install runs the same step; this standalone exists as the
  # refresh path (and for hosts that installed before the skills shipped).
  # A refresh also removes a file an earlier version left in a family's
  # folder (references/forms/), as a component renamed or dropped leaves
  # one, and says so; nothing else under references/ is touched.
  #
  # @example
  #   bin/rails g poetry:skill
  #   bin/rails g poetry:skill --agents-skills   # also for agents other than Claude Code
  class SkillGenerator < Rails::Generators::Base
    include Generators::SkillsSection

    desc "Install the poetry agent skills (usage + design + authoring) into .claude/skills/"

    class_option :agents_skills, type: :boolean, default: false,
                                 desc: "Also write the skills to .agents/skills/, where agents other than Claude " \
                                       "Code read them (done on every run once the app has an .agents folder)"

    # Step: applies the three skill directories.
    # @api private
    def install_skills
      apply_poetry_skills
    end
  end
end
