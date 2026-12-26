module Poetry
  module Docs
    module DocsHelper
      # A line of plain text whose `backtick` spans are code: a troubleshooting
      # symptom, which names what you typed or saw. Everything else is escaped.
      def docs_inline_code(text)
        safe_join(text.to_s.split(/(`[^`]+`)/).map do |piece|
          piece.match?(/\A`[^`]+`\z/) ? tag.code(piece[1...-1]) : piece
        end)
      end

      # An example section: title + Preview/Code tabs inside a Card. The
      # preview renders the partial; the code tab shows ITS OWN source (the
      # reader sees exactly what they would write).
      def docs_example(section, slug, name)
        partial = "examples/#{section}/#{slug}/#{name}"
        source = Poetry::Docs.root.join("app/views/examples/#{section}/#{slug}/_#{name}.html.erb").read

        render "shared/example",
               partial: partial,
               source: source.strip,
               section: section,
               slug: slug,
               name: name,
               heading: name.tr("_", " ").capitalize,
               note: example_note(section, slug)
      end

      # A muted note shown IN the preview box (not the copied source), for the
      # rare example whose server-side render is intentionally blank. The adapter
      # chart emits a mount + spec for a CLIENT engine (Chart.js, etc.); the docs
      # never load one (server-SVG is the whole pitch), so its mount is empty.
      def example_note(section, slug)
        return unless section == "charts" && slug == "adapter"

        "poetry draws charts as server-side SVG. This adapter is the opt-in path for a client " \
          "engine (Chart.js, etc.) — it emits a themed mount and chart-spec for your registered " \
          "adapter to draw into. These docs don't load a client engine, so the mount is empty here; " \
          "the Code tab shows the mount and spec."
      end

      # Example partial names for a page, in filesystem order with "default"
      # pinned first.
      def docs_examples_for(section, slug)
        dir = Poetry::Docs.root.join("app/views/examples/#{section}/#{slug}")
        return [] unless dir.exist?

        dir.glob("_*.html.erb")
           .map { |file| file.basename.to_s.delete_prefix("_").delete_suffix(".html.erb") }
           .sort_by { |name| [ name == "default" ? 0 : 1, name ] }
      end

      # The pagination Adapters section's usage snippet lives here because ERB
      # tags can't be embedded in a Ruby string inside a template (the literal
      # %> would close the surrounding scriptlet).
      def pagination_adapter_usage
        <<~ERB.strip
          <%= paginate @products, siblings: 2 %>

          <%= poetry_pagy_nav(@pagy, edges: :icons) %>

          <%= will_paginate @products, renderer: PoetryLinkRenderer,
                            poetry: { current_variant: :filled } %>
        ERB
      end

      # The InboxLink page's snippets for an app built on Rails' authentication
      # generator: the line the password reset adds, then the sign-in page's.
      def inbox_link_rails_usage
        <<~RUBY.strip
          # app/controllers/passwords_controller.rb, in create, before the redirect
          flash[:inbox_for] = params[:email_address]
        RUBY
      end

      # The sign-in page's half of the Rails snippet (ERB tags can't live in
      # Ruby strings inside a template).
      def inbox_link_rails_view
        <<~ERB.strip
          <%# app/views/sessions/new.html.erb, under the notice %>
          <% if flash[:inbox_for] %>
            <%= poetry_inbox_link(email: flash[:inbox_for], from: ApplicationMailer.default[:from],
                                  variant: :inline) %>
          <% end %>
        ERB
      end

      # The InboxLink page's snippets for Devise with :confirmable: the
      # registrations controller that keeps the address.
      def inbox_link_devise_usage
        <<~RUBY.strip
          # config/routes.rb
          devise_for :users, controllers: { registrations: "users/registrations" }

          # app/controllers/users/registrations_controller.rb
          class Users::RegistrationsController < Devise::RegistrationsController
            protected

            def after_inactive_sign_up_path_for(resource)
              flash[:inbox_for] = resource.email
              super
            end
          end
        RUBY
      end

      # The layout's half of the Devise snippet.
      def inbox_link_devise_view
        <<~ERB.strip
          <%# app/views/layouts/application.html.erb, where the flash renders %>
          <% if flash[:inbox_for] %>
            <%= poetry_inbox_link(email: flash[:inbox_for], from: Devise.mailer_sender,
                                  variant: :inline) %>
          <% end %>
        ERB
      end

      # The domains the InboxLink page's provider table lists for one
      # provider: the first few, and how many more. A provider with none of
      # its own serves companies' domains (found by provider: :auto).
      def inbox_link_domains(provider, shown: 4)
        return "a company's own domain" if provider.domains.empty?

        listed = provider.domains.first(shown).join(", ")
        more = provider.domains.size - shown
        more.positive? ? "#{listed} and #{more} more" : listed
      end

      # The four values a Reorderable List's move sends, and what each means.
      def reorderable_list_moves
        [
          [ "first", "to the top of the whole list" ],
          [ "last", "to the bottom of the whole list" ],
          [ '{"before":42}', "just before record 42" ],
          [ '{"after":42}', "just after record 42" ]
        ]
      end

      # The Reorderable List page's migration: a position scoped to the
      # parent, the rows already there numbered, then the constraints.
      def reorderable_list_migration
        <<~RUBY.strip
          # db/migrate/20261222000000_add_position_to_slides.rb
          class AddPositionToSlides < ActiveRecord::Migration[8.1]
            def up
              add_column :slides, :position, :integer
              Slide.reset_column_information
              Slide.heal_position_column!(created_at: :asc)
              change_column_null :slides, :position, false
              add_index :slides, [:carousel_id, :position], unique: true
            end

            def down
              remove_index :slides, [:carousel_id, :position]
              remove_column :slides, :position
            end
          end
        RUBY
      end

      # The Reorderable List page's models.
      def reorderable_list_models
        <<~RUBY.strip
          # Gemfile
          gem "positioning"

          # app/models/carousel.rb
          class Carousel < ApplicationRecord
            has_many :slides, -> { order(:position, :id) }, dependent: :destroy
          end

          # app/models/slide.rb
          class Slide < ApplicationRecord
            belongs_to :carousel, touch: true
            positioned on: :carousel
          end
        RUBY
      end

      # The Reorderable List page's controller: the move, authorized, and
      # the answer for Turbo and for a form sent with no JavaScript.
      def reorderable_list_controller
        <<~RUBY.strip
          # app/controllers/slides_controller.rb
          class SlidesController < ApplicationController
            def update
              slide = Current.user.slides.find(params.expect(:id))
              slide.update!(position: params.expect(:position))

              respond_to do |format|
                format.turbo_stream { head :no_content }
                format.html { redirect_back_or_to slide.carousel, status: :see_other }
              end
            rescue Positioning::Error
              respond_to do |format|
                format.turbo_stream { head :unprocessable_content }
                format.html { redirect_back_or_to slide.carousel, alert: "That slide can't go there.", status: :see_other }
              end
            end
          end
        RUBY
      end

      # The Reorderable List page's view (ERB tags can't live in Ruby
      # strings inside a template).
      def reorderable_list_view
        <<~ERB.strip
          <%# app/views/carousels/show.html.erb %>
          <%= poetry_reorderable_list(label: "Slides") do |list| %>
            <% @carousel.slides.each do |slide| %>
              <% list.with_item(key: slide, url: slide_path(slide), label: slide.title) do %>
                <%= slide.title %>
              <% end %>
            <% end %>
          <% end %>
        ERB
      end

      # The layout line that makes a refresh a morph.
      def reorderable_list_layout
        <<~ERB.strip
          <%# app/views/layouts/application.html.erb, in <head> %>
          <%= turbo_refreshes_with method: :morph, scroll: :preserve %>
        ERB
      end

      # A system test that moves rows through the Reorderable List's tester.
      def reorderable_list_tester
        <<~RUBY.strip
          # test/system/slides_test.rb
          require "poetry/ui/testing"

          class SlidesTest < ApplicationSystemTestCase
            include Poetry::Ui::Testing

            test "putting the slides in order" do
              visit carousel_path(carousels(:launch))
              slides = poetry_reorderable_list("#slides")

              slides.move("Pricing", :up, via: :keyboard)
              slides.drag("Thanks", before: "Intro")

              assert_equal ["Thanks", "Intro", "Pricing", "Demo"], slides.labels
              assert_equal %w[Thanks Intro Pricing Demo], carousels(:launch).slides.reload.map(&:title)
            end
          end
        RUBY
      end

      # One page of a longer Reorderable List.
      def reorderable_list_paged
        <<~ERB.strip
          <%= poetry_reorderable_list(label: "Slides, page \#{@page.number}", paged: true) do |list| %>
            <% @page.records.each do |slide| %>
              <% list.with_item(key: slide, url: slide_path(slide), label: slide.title) { slide.title } %>
            <% end %>
          <% end %>
        ERB
      end

      # The four positions a reorderable Tree's move sends, and what each
      # means under the parent the move names.
      def tree_moves
        [
          [ "first", "to the top of its new parent's rows" ],
          [ "last", "to the bottom of its new parent's rows" ],
          [ '{"before":42}', "just before record 42, a row of its new parent" ],
          [ '{"after":42}', "just after record 42, a row of its new parent" ]
        ]
      end

      # The keys that move the focused row of a reorderable Tree.
      def tree_move_keys
        [
          [ "Alt + Up", "before the sibling above it" ],
          [ "Alt + Down", "after the sibling below it" ],
          [ "Alt + Shift + Right", "under the sibling above it, as its last (Indent)" ],
          [ "Alt + Shift + Left", "after its parent, a level out (Outdent)" ]
        ]
      end

      # The Tree page's migration for rows a person moves: a position
      # scoped to the parent, the rows already there numbered, then the
      # constraints.
      def tree_reorder_migration
        <<~RUBY.strip
          # db/migrate/20261225000000_add_position_to_folders.rb
          class AddPositionToFolders < ActiveRecord::Migration[8.1]
            def up
              add_column :folders, :position, :integer
              Folder.reset_column_information
              Folder.heal_position_column!(name: :asc)
              change_column_null :folders, :position, false
              add_index :folders, [:parent_id, :position], unique: true
            end

            def down
              remove_index :folders, [:parent_id, :position]
              remove_column :folders, :position
            end
          end
        RUBY
      end

      # The Tree page's model: a folder positioned within its parent, which
      # refuses a parent that is the folder itself or stands under it.
      def tree_reorder_models
        <<~RUBY.strip
          # Gemfile
          gem "positioning"

          # app/models/folder.rb
          class Folder < ApplicationRecord
            belongs_to :parent, class_name: "Folder", optional: true
            has_many :children, -> { order(:position, :id) }, class_name: "Folder", foreign_key: :parent_id,
                                                              inverse_of: :parent, dependent: :destroy
            positioned on: :parent

            scope :roots, -> { where(parent_id: nil).order(:position, :id) }

            validate :parent_is_not_under_it

            private

            def parent_is_not_under_it
              above = parent
              above = above.parent while above && above != self
              errors.add(:parent, "can't be the folder itself or a folder inside it") if above
            end
          end
        RUBY
      end

      # The Tree page's controller: the move, authorized, and the answer
      # for Turbo and for a form sent with no JavaScript.
      def tree_reorder_controller
        <<~RUBY.strip
          # app/controllers/folders_controller.rb
          class FoldersController < ApplicationController
            def index
              @folders = Current.user.folders.roots.includes(children: :children)
            end

            def update
              folder = Current.user.folders.find(params.expect(:id))
              parent = Current.user.folders.find(params[:parent_id]) if params[:parent_id].present?
              folder.update!(parent: parent, position: params.expect(:position))

              respond_to do |format|
                format.turbo_stream { head :no_content }
                format.html { redirect_back_or_to folders_path, status: :see_other }
              end
            rescue Positioning::Error, ActiveRecord::RecordInvalid
              respond_to do |format|
                format.turbo_stream { head :unprocessable_content }
                format.html { redirect_back_or_to folders_path, alert: "That folder can't go there.", status: :see_other }
              end
            end
          end
        RUBY
      end

      # The Tree page's view of rows a person moves (ERB tags can't live in
      # Ruby strings inside a template).
      def tree_reorder_view
        <<~ERB.strip
          <%# app/views/folders/index.html.erb %>
          <%= poetry_tree(label: "Folders", id: "folders", reorderable: true) do |tree| %>
            <% under = lambda do |builder, folders| %>
              <% folders.each do |folder| %>
                <% builder.with_item(text: folder.name, value: folder.id, url: folder_path(folder)) do |node| %>
                  <% under.call(node, folder.children) %>
                <% end %>
              <% end %>
            <% end %>
            <% under.call(tree, @folders) %>
          <% end %>
        ERB
      end

      # A system test that moves rows through the Tree's tester.
      def tree_reorder_tester
        <<~RUBY.strip
          # test/system/folders_test.rb
          require "poetry/ui/testing"

          class FoldersTest < ApplicationSystemTestCase
            include Poetry::Ui::Testing

            test "putting the folders in order" do
              visit folders_path
              folders = poetry_tree("#folders")

              folders.move("Budget", :up, via: :keyboard)
              folders.drag("Photos", before: "Documents")
              folders.drag("Report", onto: "Photos")

              assert_equal %w[Photos Report Documents Budget], folders.rows
              assert_equal %w[Photos Documents], Folder.roots.map(&:name)
              assert_equal folders(:photos), folders(:report).reload.parent
            end
          end
        RUBY
      end

      # The AlertDialog page's submit: snippet (same reason as above: ERB tags
      # can't live in Ruby strings inside a template).
      def alert_dialog_submit_usage
        <<~ERB.strip
          <%= button_to "Revoke", token_path(token), method: :delete, form: { id: "revoke-token" },
                        class: "hidden" %>

          <%= poetry_alert_dialog do |dialog| %>
            <% dialog.with_trigger(variant: :destructive) { "Revoke token" } %>
            <% dialog.with_title { "Revoke this token?" } %>
            <% dialog.with_description { "Services signed with it fail on their next deploy." } %>
            <% dialog.with_cancel { "Keep token" } %>
            <% dialog.with_action(variant: :destructive, submit: "revoke-token") { "Revoke token" } %>
          <% end %>
        ERB
      end

      # The Dialog page's open: snippet (same reason as above: ERB tags
      # can't live in Ruby strings inside a template).
      def dialog_server_open_usage
        <<~ERB.strip
          <%# /profile?edit=1 arrives with the editor open; /profile arrives with it closed %>
          <%# redirect a saved form to /profile, without edit=1, or a reload opens the editor again %>
          <%= poetry_dialog(open: params[:edit].present?) do |dialog| %>
            <% dialog.with_trigger(variant: :outline) { "Edit profile" } %>
            <% dialog.with_title { "Edit profile" } %>
            <%= render "form", profile: @profile %>
          <% end %>
        ERB
      end

      # The /pagination guide's per-gem setup snippets (same reason as above:
      # ERB tags can't live in Ruby strings inside a template).
      def pagination_guide_snippets
        {
          install: <<~SHELL.strip,
            bundle add kaminari                      # or: pagy / will_paginate
            bin/rails g poetry:pagination            # detects every loaded paginator
            bin/rails g poetry:pagination kaminari   # or name one: kaminari | pagy | will_paginate
          SHELL
          kaminari: <<~RUBY.strip,
            # controller - kaminari's own API, unchanged
            @products = Product.page(params[:page]).per(10)

            # view - your existing call; poetry options ride along
            <%= paginate @products, siblings: 2 %>
          RUBY
          pagy: <<~RUBY.strip,
            # controller - include Pagy::Method (ApplicationController), then
            @pagy, @products = pagy(:offset, Product.all, limit: 10)

            # view - the adapter's helper
            <%= poetry_pagy_nav(@pagy) %>
          RUBY
          jumpstart_pro: <<~RUBY.strip,
            # controller - Jumpstart Pro's own Pagination concern, unchanged
            @page, @products = paginate(Product.all)

            # view - the helper poetry-jumpstart_pro installs
            <%= poetry_pagination_nav(@page) %>
          RUBY
          will_paginate: <<~RUBY.strip
            # controller - will_paginate's own API, unchanged
            @products = Product.paginate(page: params[:page], per_page: 10)

            # view - pass the adapter renderer; poetry options under poetry:
            <%= will_paginate @products, renderer: PoetryLinkRenderer,
                              poetry: { edges: :icons } %>
          RUBY
        }
      end

      # The /optimistic-forms guide's snippets (same reason as above: ERB tags
      # can't live in Ruby strings inside a template).
      def optimistic_forms_guide_snippets
        {
          refresh: <<~ERB.strip,
            <%= turbo_refreshes_with(method: :morph, scroll: :preserve) %>
          ERB
          usage: <<~ERB.strip,
            <%# A favorite toggle: the template predicts the TOGGLED state,
                the button shows the current one. %>
            <%= poetry_optimistic_form(model: photo, attribute_name: :favorite, value: !photo.favorite) do |form| %>
              <%= form.optimistic_template dom_id(photo, "favorite-icon"), favorite_icon(!photo.favorite) %>
              <%= poetry_button(type: :submit) { favorite_icon(photo.favorite) } %>
            <% end %>

            <%# A submit that updates a region elsewhere on the page. %>
            <%= poetry_optimistic_form(url: cart_items_path, method: :post, attribute_name: :photo_id, value: photo.id) do |form| %>
              <%= form.optimistic_template "cart-count", (@cart_count + 1) %>
              <%= poetry_button(type: :submit) { "Add to cart" } %>
            <% end %>
          ERB
          server: <<~RUBY.strip,
            def update
              @photo = Photo.find(params[:id])

              if @photo.update(photo_params)
                head :no_content
              else
                flash[:alert] = "Your change could not be saved."
                head :unprocessable_entity
              end
            end
          RUBY
          correction_partial: <<~ERB.strip,
            <%# app/views/photos/_favorite_icon.html.erb - the single source of truth %>
            <span id="<%= dom_id(photo, "favorite-icon") %>"><%= favorite_icon(photo.favorite) %></span>

            <%# the prediction: the same partial, opposite state %>
            <%= form.optimistic_template do %>
              <%= turbo_stream.update dom_id(photo, "favorite-icon") do %>
                <%= favorite_icon(!photo.favorite) %>
              <% end %>
            <% end %>
          ERB
          correction_server: <<~RUBY.strip,
            # the authoritative success response
            render turbo_stream: turbo_stream.update(
              ActionView::RecordIdentifier.dom_id(@photo, "favorite-icon"),
              partial: "photos/favorite_icon", locals: { photo: @photo }
            )
          RUBY
          streams: <<~ERB.strip
            <%= form.optimistic_template do %>
              <%= turbo_stream.update("cart-count") { @cart_count + 1 } %>
              <%= turbo_stream.remove(dom_id(photo, "add-button")) %>
            <% end %>
          ERB
        }
      end

      # The /theming guide's ERB snippets (same reason as above).
      # The /stimulus guide's samples (same reason: ERB tags can't live in Ruby
      # strings inside a template). Every one of them was rendered against the
      # real components before it was written down.
      def stimulus_guide_snippets
        {
          compose: <<~ERB.strip,
            <%= poetry_dialog(data: { controller: "cart", action: "keydown.esc->cart#log", cart_sku_value: "A1" }) do |dialog| %>
              <% dialog.with_trigger(variant: :outline, data: { action: "click->cart#track" }) { "Edit profile" } %>
              <% dialog.with_title { "Edit profile" } %>
              Profile form goes here.
            <% end %>
          ERB
          compose_output: <<~HTML.strip,
            <div data-component="dialog" data-controller="cart poetry--core--dialog"
                 data-action="keydown.esc->cart#log" data-cart-sku-value="A1" ...>
              <button data-action="poetry--core--dialog#open click->cart#track" ...>Edit profile</button>
              ...
          HTML
          listen: <<~ERB.strip,
            <%# on the component root %>
            <%= poetry_tabs(..., data: { controller: "analytics", action: "poetry:tabs:change->analytics#track" }) do |tabs| %>
              ...
            <% end %>

            <%# or on any ancestor: events bubble, and overlay content that portals
                to <body> still reaches this element through the portal bridge %>
            <div data-controller="analytics" data-action="poetry:combobox:select->analytics#pick">
              <%= poetry_combobox(name: "sku", ...) %>
            </div>
          ERB
          drive: <<~ERB.strip,
            <%= poetry_dialog do |dialog| %>
              <% dialog.with_trigger(variant: :destructive) { "Delete" } %>
              <% dialog.with_title { "Delete this project?" } %>
              <%= form_with url: project_path(@project), method: :delete do |form| %>
                <%= poetry_button(variant: :ghost, type: :button,
                                  data: { action: "click->poetry--core--dialog#close" }) { "Cancel" } %>
                <%= poetry_button(variant: :destructive) { "Delete" } %>
              <% end %>
            <% end %>
          ERB
          declare: <<~RUBY3.strip,
            # app/components/cart_dialog.rb
            class CartDialog < Poetry::Ui::Dialog::Component
              option :sku, :string

              use_stimulus do
                on :root, extend: true do      # extend: append to Dialog's own root wiring
                  controller "cart" do          # a String is your identifier, verbatim
                    register                    # data-controller="poetry--core--dialog cart"
                    action :log, on: "keydown.esc"
                    value :sku                  # data-cart-sku-value from the option
                  end
                end
              end
            end
          RUBY3
          escape_hatch: <<~RUBY3.strip,
            # inside a component: one Attributes instance shared by every builder
            stimulus_attributes("cart") do |cart|
              cart.register_controller
              cart.with_action(:log, on: "keydown.esc")
              cart.with_target(:row)
              cart.with_value(:sku, sku)
            end
            # => { "data-controller" => "cart", "data-action" => "keydown.esc->cart#log",
            #      "data-cart-target" => "row", "data-cart-sku-value" => "A1" }
          RUBY3
          behavior_ruby: <<~RUBY3.strip,
            # app/components/shortcut_list.rb: a list of your own, with Poetry's arrow-key focus
            class ShortcutList < Poetry::Core::Component
              use_stimulus do
                on :root do
                  behavior :roving_focus, orientation: :vertical, loop: true  # the wiring Tabs and Menubar declare
                  controller "shortcuts" do                                    # yours, beside it
                    register
                    action :run, on: event(:roving_focus, :entry)              # as focus lands on an item
                  end
                end
              end
            end
          RUBY3
          behavior_js: <<~JS.strip,
            // app/javascript/controllers/shortcuts_controller.js
            import { Controller } from "@hotwired/stimulus"
            import { useEscape } from "@poetry/controllers/behaviors/escape"
            import { useListen } from "@poetry/controllers/behaviors/listen"
            import { teardown } from "@poetry/controllers/helpers/scope"

            export default class extends Controller {
              connect() {
                useEscape(this, () => this.close())                       // capture-phase Escape, IME cancels filtered
                useListen(this, window, "resize", () => this.measure())   // removed for you, with everything else
              }

              disconnect() {
                teardown(this)   // every listener, timer and portal this connect set up, newest first
              }

              // run(event), close() and measure() are yours
            }
          JS
          extend_js: <<~JS.strip,
            // app/javascript/controllers/index.js
            import { application } from "controllers/application"
            import { registerPoetryControllers } from "@poetry/controllers"
            import DialogController from "@poetry/controllers/dialog_controller"

            class CartDialogController extends DialogController {
              open() {
                super.open()
                this.dispatch("opened", { prefix: "cart" })   // cart:opened
              }
            }

            registerPoetryControllers(application)
            application.register("poetry--core--dialog", CartDialogController)  // the later registration wins
          JS
          tooling: <<~SHELL.strip,
            bin/rails poetry:check       # identifiers, actions, targets, typed values - attributes and data: keywords alike
            bin/rails g poetry:editor    # .stimulus-lsp/config.json: the editor keeps checking YOUR controllers
          SHELL
          guard: <<~RUBY3.strip
            class CheckoutTest < ApplicationSystemTestCase
              include Poetry::Ui::Testing

              test "every Poetry controller on the page is registered" do
                visit checkout_path
                assert_poetry_controllers_registered
              end
            end
          RUBY3
        }
      end

      # The Where State Lives guide's one excerpt: an option per tier.
      def state_guide_snippet
        <<~ERB.strip
          <%= poetry_calendar(name: "event[on]", selected: @event.on) %>             <%# durable: the record, through a real input %>
          <%= poetry_collapsible(open: params[:details] == "1") do |panel| %>        <%# addressable: the URL opens it %>
          <%= poetry_sidebar(open: cookies[:sidebar_state] != "false") do |shell| %> <%# preference: the cookie's last choice %>
        ERB
      end

      def theming_guide_snippets
        {
          color_scheme_head: <<~ERB.strip,
            <head>
              <%= poetry_color_scheme_script %>
              <%# ...stylesheet and javascript tags... %>
            </head>
          ERB
          color_scheme_toggle: <<~ERB.strip,
            <%# a component refuses an inline handler it is handed; trusted_attributes: says this one is the app's own %>
            <%= poetry_button(variant: :ghost, size: :icon, label: "Toggle dark mode",
                              trusted_attributes: { onclick: "Poetry.colorScheme.toggle()" }) do %>
              <%= poetry_icon(name: :"sun-moon") %>
            <% end %>
          ERB
          portal_container: <<~ERB.strip
            <div class="my-scoped-theme">
              <div id="scoped-overlays"></div>
              <%= poetry_popover("data-poetry-portal-container": "scoped-overlays") do |popover| %>
                <% popover.with_trigger(variant: :outline) { "Open" } %>
                <% popover.with_title { "Stays in the scope" } %>
              <% end %>
            </div>
          ERB
        }
      end

    # The user's explicit sidebar disclosure choices (written by the
    # sidebar-sections Stimulus controller as a name => open map). An
    # explicit choice overrides the current-section default when the
    # sidebar re-renders on the next visit.
    def sidebar_section_states
      value = JSON.parse(cookies[:docs_sidebar].to_s)
      value.is_a?(Hash) ? value : {}
    rescue JSON::ParserError
      {}
    end

    # The data attributes for a container of links that lead into sidebar
    # sections (href => section title): a click on a mapped link records
    # that section as open (the same cookie the section triggers write)
    # before the link is followed, so a remembered collapse never hides
    # the section the link just led to.
    def sidebar_opener(links)
      { controller: "sidebar-sections", action: "click->sidebar-sections#open",
        sidebar_sections_links_value: links.to_json }
    end

    # What a block's preview is rendered with, beyond its own defaults.
    # The chat block posts to the Composer page's scripted reply, so its
    # preview sends, streams and stops as a host's would; the ids that
    # endpoint answers to are the block's own ("chat", "chat-thread").
    def block_preview_locals(slug)
      return {} unless slug == "chat"

      { url: composer_demo_messages_path(composer: "chat"), stop_url: composer_demo_stop_path(composer: "chat") }
    end

    # A block rendered for its preview. The template keeps the host routes
    # a host copies (/pricing, /signup), which this site does not have, so
    # the preview points its root-relative links at "#" rather than at a
    # missing page. Relative links (the stepper's ?step=2) keep working,
    # and the Code tab still shows the real routes.
    def block_preview(slug, source)
      html = render(inline: source, locals: block_preview_locals(slug))
      html.to_str.gsub(%r{href="/(?!/)[^"]*"}, 'href="#"').html_safe # rubocop:disable Rails/OutputSafety
    end

    # Example/block source panels ride the CodeBlock component: the
    # theme-owned syntax palette replaces the vendored GitHub rouge.css, and
    # every code tab gains the copy affordance.
    # Highlighting is a pure function of the source and the gem version (the
    # CodeBlock component owns the markup), and the rendered block carries no
    # per-request ids, so the fragment caches safely across requests.
    def highlight_erb(source)
      key = [ "docs", "highlight", Poetry::Ui::VERSION, Digest::SHA256.hexdigest(source) ]
      Poetry::Docs.config.cache_store.fetch(key, expires_in: 1.week) do
        poetry_code_block(code: source, language: "erb", label: "Example source", line_numbers: true).to_str
      end.html_safe # rubocop:disable Rails/OutputSafety
    end
    end
  end
end
