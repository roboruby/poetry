# frozen_string_literal: true

module Poetry
  module Generators
    # The Claude Code skills, shared by poetry:install and the standalone
    # poetry:skill (the refresh path - re-run after updating poetry gems):
    #
    #   .claude/skills/poetry/           GENERATED from the live registry
    #   .claude/skills/poetry-design/    curated taste layer (static templates)
    #   .claude/skills/poetry-component/ authoring layer: anatomy, docs
    #                                    standard, audit checklist (static)
    #
    # The usage skill is an index for each family and a file for each
    # component and block, in a folder a family (references/forms/). A
    # refresh removes from those folders a file it no longer writes, and
    # touches nothing else under references/.
    #
    # Same Thor note as AgentsSection: only methods on the generator class
    # register as steps, so each generator declares its own public step and
    # calls apply_poetry_skills.
    #
    # @api private
    module SkillsSection
      SKILLS_DIR = ".claude/skills"
      # Where agents other than Claude Code read a project's skills.
      AGENTS_SKILLS_DIR = ".agents/skills"
      # The directory whose presence says the app keeps things for them.
      AGENTS_DIR = ".agents"
      DESIGN_TEMPLATES = File.expand_path("skill/templates/poetry-design", __dir__)
      COMPONENT_TEMPLATES = File.expand_path("skill/templates/poetry-component", __dir__)

      # Writes or refreshes the three skill directories under
      # .claude/skills/, and says so when the host ignores that directory:
      # the files still serve this checkout, but the committed AGENTS.md
      # points every agent at them, so a teammate's or CI's clone needs
      # the refresh command (or the directory un-ignored).
      def apply_poetry_skills
        skill_places.each { |place| write_skills_to(place) }
        announce_ignored_skills if skills_ignored?
      end

      # Writes or refreshes the three skills under one folder, and takes
      # out of a family's folder what an earlier run left there.
      # @api private
      def write_skills_to(place)
        # Generated artifacts, refreshed like the vendored CSS: no overwrite
        # prompt (an upgrade re-run asked four questions, and a piped stdin
        # answered yes). `--skip` keeps a file that exists, for a host that
        # hand-edited one - a config force would beat that flag, so it is
        # passed only when --skip was not. Under it nothing is removed
        # either: the run leaves every file it finds as it found it.
        force = !options[:skip]
        poetry_skill_sets.each do |name, files|
          files.each { |relative, content| create_file "#{place}/#{name}/#{relative}", content, force: force }
          next unless force

          skill_files_left_behind(File.join(destination_root, place, name), files.keys).each do |relative|
            remove_file "#{place}/#{name}/#{relative}"
          end
        end
      end

      # The files an earlier version left in a skill: a `.md` directly
      # inside a folder this version writes under references/ (a family's,
      # the blocks') that it no longer writes, as a component renamed or
      # dropped leaves one. Those folders are the generator's, and nothing
      # else is: a file beside them, a folder an app added, a folder of a
      # gem no longer in the bundle and a file of another kind are never
      # named. `bin/poetry doctor` reads an install with the same method.
      #
      # @param root [String] the skill's folder on disk
      # @param written [Array<String>] the paths this version writes, relative to it
      # @return [Array<String>] the paths left behind, relative to the folder, sorted
      # @api private
      def skill_files_left_behind(root, written)
        folders = written.grep(%r{\Areferences/[^/]+/[^/]+\.md\z}).map { |path| File.dirname(path) }.uniq
        found = folders.flat_map do |folder|
          Dir.glob("*.md", base: File.join(root, folder)).map { |file| "#{folder}/#{file}" }
        end
        (found - written).sort
      end

      # The three skills, name => { path => content }.
      # @api private
      def poetry_skill_sets
        @poetry_skill_sets ||= { "poetry" => Poetry::Ui.skill_files(host_registry: Poetry::Ui.host_registry),
                                 "poetry-design" => design_skill_files,
                                 "poetry-component" => component_skill_files }
      end

      # Where the skills are written: Claude Code's folder always, and the
      # folder other agents read when the app already keeps one (.agents)
      # or the run asks for it (--agents-skills). poetry:editor writes
      # them there too when it wires Codex or Gemini CLI, which read that
      # folder. Once written there, the folder's own presence brings every
      # later run back to refresh it.
      # @api private
      def skill_places
        other = options[:agents_skills] || File.directory?(File.join(destination_root, AGENTS_DIR))
        other ? [SKILLS_DIR, AGENTS_SKILLS_DIR] : [SKILLS_DIR]
      end

      # Notes that the skills directory is gitignored.
      # @api private
      def announce_ignored_skills
        say_status :note, "#{SKILLS_DIR} is gitignored here, so the skills stay local to this checkout - " \
                          "teammates and CI get them with `bin/rails g poetry:skill`, or un-ignore the directory",
                   :cyan
      end

      # Whether git ignores the skills directory in the destination: true
      # only on an ignored answer (exit 0). No git on the PATH (system
      # returns nil), no repository (128), or not ignored (1) all read as
      # "nothing to say" - the write itself never depends on git.
      # @api private
      def skills_ignored?
        system("git", "-C", destination_root.to_s, "check-ignore", "-q", SKILLS_DIR,
               out: File::NULL, err: File::NULL) == true
      end

      # Path => content for the curated skills - the eval harness writes
      # these without a Thor context (the agents_section_text pattern:
      # Object.new.extend(SkillsSection).design_skill_files).
      def design_skill_files
        static_skill_files(DESIGN_TEMPLATES)
      end

      # Path => content for the poetry-component authoring skill (static
      # templates).
      def component_skill_files
        static_skill_files(COMPONENT_TEMPLATES)
      end

      # Path => content for every .md under a template root.
      def static_skill_files(templates)
        root = Pathname(templates)
        Dir.glob(root.join("**/*.md").to_s).to_h do |file|
          [Pathname(file).relative_path_from(root).to_s, File.read(file)]
        end
      end
    end
  end
end
