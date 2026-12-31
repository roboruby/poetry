# frozen_string_literal: true

module Poetry
  module Ui
    # The recipes channel: multi-file payloads served
    # through the registry beside components and blocks. Every definition's
    # files are LAZY callables over gem-shipped sources - the same files
    # the generators install - so the projection cannot drift from the
    # generator path. Names share the flat kebab namespace (RegistryIndex
    # collision-checks recipes against components and blocks at first
    # touch).
    module Recipes
      # Gem-relative path of the scaffold override template set.
      SCAFFOLD_TEMPLATES = "lib/generators/poetry/scaffold_templates/templates"
      # Gem-relative path holding the screen-slice and embed sources.
      SCREEN_SOURCES = "lib/generators/poetry/recipes"

      class << self
        # Every recipe definition, in registry order: the agent embed, the
        # three skill bundles, the scaffold-template set, and the screen
        # slices.
        #
        # @return [Array<Hash>] name/title/description + lazy "files"
        def definitions
          [agent_embed, skill_poetry, skill_poetry_design, skill_poetry_component, scaffold_templates,
           screen(
             "screen-data-index", title: "Data index screen",
                                  description: "The data-index block as a working feature slice: OrdersController, " \
                                               "its index view rendering the block, and a test. Add " \
                                               "`resources :orders, only: :index` to routes.",
                                  dependencies: ["data-index"]
           ),
           screen(
             "screen-settings", title: "Settings screen",
                                description: "A settings page composed from the page-header, section-card, and " \
                                             "destructive-panel blocks: SettingsController, the composed view, " \
                                             "and a test. Add `resource :settings, only: :show` to routes.",
                                dependencies: %w[page-header section-card destructive-panel]
           ),
           screen(
             "screen-chat", title: "Chat screen",
                            description: "The chat block as a working feature slice: ChatsController (show, " \
                                         "create, stop) with a stand-in reply where your model goes, the screen " \
                                         "view, the row partial a message is appended with, and tests. Add " \
                                         "`resource :chat, only: %i[show create] do post :stop end` to routes.",
                            dependencies: ["chat"]
           ),
           screen(
             "screen-chat-ruby-llm", title: "Chat screen on RubyLLM",
                                     description: "The chat block answered by a model through RubyLLM 2: " \
                                                  "ChatsController and MessagesController, ChatResponseJob " \
                                                  "writing the reply into the page as Markdown while it is " \
                                                  "written, Stop, the turn recorded on the chat (ChatTurn), " \
                                                  "a reply's cited sources and its thumbs, how a stopped or " \
                                                  "failed turn ended kept in the transcript, the views and " \
                                                  "tests (the job's among them, against a scripted provider). " \
                                                  "Run `bin/rails g ruby_llm:install` first, `include " \
                                                  "ChatTurn` in Chat, and add the columns: `bin/rails g " \
                                                  "migration AddRespondingSinceToChats " \
                                                  "responding_since:datetime` and `bin/rails g migration " \
                                                  "AddNoteAndFeedbackToMessages note:string feedback:string`. " \
                                                  "Add `resources :chats, only: %i[new create show] do post " \
                                                  ":stop, on: :member; resources :messages, only: %i[create " \
                                                  "update] end` to routes.",
                                     dependencies: ["chat"]
           ),
           screen(
             "screen-workspace-ruby-llm", title: "Workspace screen on RubyLLM",
                                          description: "The RubyLLM chat with a canvas beside it, where the model " \
                                                       "answers with screens (stats, tables, charts, forms): " \
                                                       "WorkspacesController and WorkspaceSurfacesController, the " \
                                                       "tools that put a screen up, change it and take it down, a " \
                                                       "stand-in orders tool where your data goes, the screens kept " \
                                                       "with the chat (ChatWorkspace, WorkspaceEvent) and tests, a " \
                                                       "whole turn among them. The model sends named components, " \
                                                       "never markup or Ruby, and poetry-agent checks each one. It " \
                                                       "needs poetry-agent, poetry-charts for the charts (wired by " \
                                                       "`bin/rails g poetry:install --charts`), and the " \
                                                       "screen-chat-ruby-llm recipe set up (installed with this " \
                                                       "one). `include ChatWorkspace` in Chat on a line after " \
                                                       "`include ChatTurn`, and add the table: `bin/rails g " \
                                                       "migration CreateWorkspaceEvents chat:references title:string " \
                                                       "payload:json`. Add `resources :workspaces, only: %i[new " \
                                                       "create show] do resources :surfaces, only: %i[create " \
                                                       "destroy], controller: \"workspace_surfaces\" end` to routes.",
                                          dependencies: ["screen-chat-ruby-llm"]
           )]
        end

        private

        # The poetry skill bundle recipe.
        def skill_poetry
          {
            "name" => "skill-poetry",
            "title" => "poetry skill bundle",
            "description" => "The component-usage Claude Code skill (SKILL.md, an index for each " \
                             "family, a file for each component and block), generated from the " \
                             "live registry - the same files `bin/rails g poetry:skill` installs.",
            "files" => lambda {
              Poetry::Ui.runtime_skill_files.map do |rel, content|
                { "path" => rel, "target" => ".claude/skills/poetry/#{rel}", "content" => content }
              end
            }
          }
        end

        # The poetry-design skill bundle recipe.
        def skill_poetry_design
          {
            "name" => "skill-poetry-design",
            "title" => "poetry-design skill bundle",
            "description" => "The design-taste Claude Code skill (theme / compose / audit / study " \
                             "references) - the same files `bin/rails g poetry:skill` installs.",
            "files" => lambda {
              require "generators/poetry/skills_section"
              files = Object.new.extend(Poetry::Generators::SkillsSection).design_skill_files
              files.map do |rel, content|
                { "path" => rel, "target" => ".claude/skills/poetry-design/#{rel}", "content" => content }
              end
            }
          }
        end

        # The poetry-component skill bundle recipe.
        def skill_poetry_component
          {
            "name" => "skill-poetry-component",
            "title" => "poetry-component skill bundle",
            "description" => "The component-authoring Claude Code skill (anatomy / documentation / " \
                             "audit references) - the same files `bin/rails g poetry:skill` installs.",
            "files" => lambda {
              require "generators/poetry/skills_section"
              files = Object.new.extend(Poetry::Generators::SkillsSection).component_skill_files
              files.map do |rel, content|
                { "path" => rel, "target" => ".claude/skills/poetry-component/#{rel}", "content" => content }
              end
            }
          }
        end

        # The scaffold override set: static .tt files whose targets mirror
        # `poetry:scaffold_templates` exactly - Rails does the
        # parameterization later, so the payload needs none.
        def scaffold_templates
          {
            "name" => "scaffold-templates",
            "title" => "poetry scaffold templates",
            "description" => "The lib/templates override set that makes the STANDARD `rails g " \
                             "scaffold` emit poetry-composed views and a matching controller - " \
                             "the same files `bin/rails g poetry:scaffold_templates` copies.",
            "files" => lambda {
              base = Poetry::Ui.root.join(SCAFFOLD_TEMPLATES)
              base.glob("*.tt").sort.map do |file|
                name = file.basename.to_s
                target = if name == "controller.rb.tt"
                           "lib/templates/rails/scaffold_controller/controller.rb.tt"
                         else
                           "lib/templates/erb/scaffold/#{name}"
                         end
                { "path" => name, "target" => target, "content" => file.read }
              end
            }
          }
        end

        # The in-page GUI agent loader: the Turbo-hardened page-agent
        # embed as a copy-in Stimulus controller - CDN-pinned script,
        # opt-in, BYO key, and the poetry operator ground rules embedded
        # as fallback instructions.
        def agent_embed
          {
            "name" => "agent-embed",
            "title" => "In-page agent embed",
            "description" => "An opt-in page-agent loader for a poetry app as a Stimulus " \
                             "controller: pinned CDN script (?autoInit=false), session-only " \
                             "BYO key, Turbo-hardened (remounts on turbo:load, idle-only " \
                             "rebuild, module-init catch-up), poetry operator instructions " \
                             "built in. Wire a form with targets model/baseUrl/apiKey/status.",
            "files" => lambda {
              base = Poetry::Ui.root.join(SCREEN_SOURCES, "agent_embed")
              base.glob("**/*").select(&:file?).sort.map do |file|
                rel = file.relative_path_from(base).to_s
                { "path" => rel, "target" => rel, "content" => file.read }
              end
            }
          }
        end

        # A screen recipe from its sources, with its dependencies.
        def screen(name, title:, description:, dependencies:)
          {
            "name" => name,
            "title" => title,
            "description" => description,
            "registry_dependencies" => dependencies,
            "files" => lambda {
              base = Poetry::Ui.root.join(SCREEN_SOURCES, name.tr("-", "_"))
              base.glob("**/*").select(&:file?).sort.map do |file|
                rel = file.relative_path_from(base).to_s
                { "path" => rel, "target" => rel, "content" => file.read }
              end
            }
          }
        end
      end
    end
  end
end
