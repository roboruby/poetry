# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module FileInput
      class ComponentTest < ViewComponent::TestCase
        DIRECT = "/rails/active_storage/direct_uploads"

        def test_the_dropzone_wires_the_file_drop_behavior_beside_its_own_controller
          doc = render_inline(Component.new(variant: :dropzone, name: "files[]", multiple: true, accept: "image/*,.pdf",
                                            max_size: 1024, max_files: 3, paste: true))
          root = doc.at_css("[data-slot=file-input]")

          assert_equal "poetry--core--file-drop poetry--core--file-input", root["data-controller"]
          assert_equal "image/*,.pdf", root["data-poetry--core--file-drop-accept-value"]
          assert_equal "true", root["data-poetry--core--file-drop-multiple-value"]
          assert_equal "1024", root["data-poetry--core--file-drop-max-size-value"]
          assert_equal "3", root["data-poetry--core--file-drop-max-files-value"]
          assert_equal "true", root["data-poetry--core--file-drop-paste-value"]
          assert_nil root["data-poetry--core--file-drop-min-size-value"], "an unset limit declares nothing"
          assert_includes root["data-action"], "poetry:file-drop:files->poetry--core--file-input#files"
          messages = JSON.parse(root["data-poetry--core--file-drop-messages-value"])

          assert_equal Component::REJECTION_CODES.values.sort, messages.keys.sort
          assert_equal "{name} is larger than {size}", messages["file-too-large"]
        end

        def test_the_native_input_is_both_controllers_target_and_carries_the_native_attributes
          doc = render_inline(Component.new(variant: :dropzone, name: "shots[]", multiple: true, accept: "image/*",
                                            camera: :environment, directory: true))
          input = doc.at_css("input[type=file]")

          assert_equal "input", input["data-poetry--core--file-drop-target"]
          assert_equal "input", input["data-poetry--core--file-input-target"]
          assert_equal "environment", input["capture"]
          assert input["webkitdirectory"], "directory: true asks the picker for folders"
          assert input["multiple"]
          assert_equal "sr-only", input["class"]
          assert_nil input["data-direct-upload-url"], "no direct uploads unless asked"
        end

        def test_without_direct_uploads_the_controller_runs_no_upload_mode
          root = render_inline(Component.new(variant: :dropzone, name: "f")).at_css("[data-slot=file-input]")

          assert_equal "none", root["data-poetry--core--file-input-upload-value"]
          assert_equal "f", root["data-poetry--core--file-input-name-value"]
          assert_nil root["data-poetry--core--file-input-url-value"]
          assert_equal "false", root["data-poetry--core--file-input-preview-value"]
          messages = JSON.parse(root["data-poetry--core--file-input-messages-value"])

          assert_equal %w[busy failed unavailable], messages.keys.sort
        end

        def test_direct_upload_url_puts_rails_own_flow_on_the_input
          doc = render_inline(Component.new(variant: :dropzone, name: "docs[]", multiple: true,
                                            direct_upload_url: DIRECT))

          assert_equal DIRECT, doc.at_css("input[type=file]")["data-direct-upload-url"],
                       "Rails' submit handler reads it"
          root = doc.at_css("[data-slot=file-input]")

          assert_equal "on_submit", root["data-poetry--core--file-input-upload-value"]
          assert_equal DIRECT, root["data-poetry--core--file-input-url-value"]
        end

        def test_immediate_uploads_keep_the_endpoint_off_the_input_and_on_the_controller
          doc = render_inline(Component.new(variant: :dropzone, name: "photos[]", multiple: true,
                                            direct_upload_url: DIRECT,
                                            upload: :immediate, preview: true))

          assert_nil doc.at_css("input[type=file]")["data-direct-upload-url"], "Rails must not upload these at submit"
          root = doc.at_css("[data-slot=file-input]")

          assert_equal "immediate", root["data-poetry--core--file-input-upload-value"]
          assert_equal DIRECT, root["data-poetry--core--file-input-url-value"]
          assert_equal "true", root["data-poetry--core--file-input-preview-value"]
        end

        def test_immediate_without_an_endpoint_raises
          error = assert_raises(ArgumentError) do
            render_inline(Component.new(variant: :dropzone, name: "f", upload: :immediate))
          end

          assert_match(/upload: :immediate needs direct_upload: true or direct_upload_url:/, error.message)
        end

        def test_direct_upload_true_without_the_route_names_the_fix
          error = assert_raises(ArgumentError) do
            render_inline(Component.new(variant: :dropzone, name: "f", direct_upload: true))
          end

          assert_equal "FileInput direct_upload: true needs Active Storage's direct uploads route " \
                       "(config.active_storage.draw_direct_upload_route) - or pass direct_upload_url:", error.message
        end

        # A host that has drawn Active Storage's direct uploads route.
        class RoutedController < ActionController::Base
          helper_method :rails_direct_uploads_url

          def rails_direct_uploads_url = "http://test.host#{DIRECT}"
        end

        def test_direct_upload_true_takes_the_route_the_host_has_drawn
          doc = with_controller_class(RoutedController) do
            render_inline(Component.new(variant: :dropzone, name: "f", direct_upload: true))
          end

          assert_equal "http://test.host#{DIRECT}", doc.at_css("input[type=file]")["data-direct-upload-url"]
          assert_equal "on_submit", doc.at_css("[data-slot=file-input]")["data-poetry--core--file-input-upload-value"]
        end

        def test_the_chip_template_carries_every_seat_the_uploads_fill
          doc = render_inline(Component.new(variant: :dropzone, name: "f"))
          template = doc.at_css("template[data-slot=file-input-item-template]")

          assert_equal "template", template["data-poetry--core--file-input-target"]
          chip = Nokogiri::HTML5.fragment(template.inner_html).at_css("[data-slot=attachment]")

          assert chip, "one Attachment chip inside the template"
          assert_equal "done", chip["data-upload-state"]
          assert_equal "sm", chip["data-size"]
          %w[attachment-media attachment-title attachment-description attachment-progress].each do |slot|
            assert chip.at_css("[data-slot=#{slot}]"), "the #{slot} seat"
          end
          progress = chip.at_css("[data-slot=attachment-progress]")

          assert_equal "progressbar", progress["role"]
          assert progress["hidden"], "the bar shows while uploading"
          retry_button = chip.at_css("[data-upload-action=retry]")
          remove_button = chip.at_css("[data-upload-action=remove]")

          assert_equal "click->poetry--core--file-input#retry", retry_button["data-action"]
          assert retry_button["hidden"], "retry shows after a failure"
          assert_equal "click->poetry--core--file-input#remove", remove_button["data-action"]
          assert_equal "Remove", remove_button["aria-label"]
          assert doc.at_css("[data-slot=file-input-items][data-poetry--core--file-input-target=items]")
        end

        def test_the_rejections_list_and_the_clear_button_start_hidden
          doc = render_inline(Component.new(variant: :dropzone, name: "f"))
          errors = doc.at_css("[data-slot=file-input-errors]")

          assert_equal "alert", errors["role"]
          assert errors["hidden"]
          assert_equal "errors", errors["data-poetry--core--file-input-target"]
          assert doc.at_css("[data-slot=file-input-clear]")["hidden"]
          assert_nil doc.at_css("[data-slot=file-input-overlay]"), "no overlay unless asked"
        end

        def test_overlay_renders_the_full_window_surface_and_declares_the_value
          doc = render_inline(Component.new(variant: :dropzone, name: "f", overlay: true))

          assert_equal "true", doc.at_css("[data-slot=file-input]")["data-poetry--core--file-drop-overlay-value"]
          overlay = doc.at_css("[data-slot=file-input-overlay]")

          assert_equal "true", overlay["aria-hidden"]
          assert_includes overlay.text, "Drop files to add them"
        end

        def test_the_input_variant_renders_the_input_component_with_camera_and_direct_upload
          doc = render_inline(Component.new(name: "photo", accept: "image/*", camera: :user, direct_upload_url: DIRECT,
                                            "aria-label": "Photo"))
          input = doc.at_css("input[type=file]")

          assert_equal "user", input["capture"]
          assert_equal "Photo", input["aria-label"]
          assert_equal DIRECT, input["data-direct-upload-url"]
          assert_nil doc.at_css("[data-controller]"), "the plain control carries no JavaScript"
        end

        def test_camera_and_upload_are_closed_vocabularies
          assert_raises(ArgumentError) { Component.new(name: "f", camera: :selfie) }
          assert_raises(ArgumentError) { Component.new(name: "f", upload: :whenever) }
        end

        def test_the_behavior_rule_leads_the_agent_rules
          rules = Component.agent_rules

          assert_match(/advisory/, rules.first)
          assert_includes rules, Component::AGENT_RULES.first
        end

        def test_the_plain_input_takes_many_files_only_when_asked
          one = render_inline(Component.new(name: "file", "data-kind": "upload")).at_css('input[type="file"]')
          many = render_inline(Component.new(name: "files[]", multiple: true)).at_css('input[type="file"]')

          assert_equal [false, true, "upload"], [one.key?("multiple"), many.key?("multiple"), one["data-kind"]]
        end

        def test_the_dropzones_real_input_carries_the_states_it_is_given
          bare = render_inline(Component.new(variant: :dropzone, name: "f")).at_css('[data-slot="file-input-control"]')
          full = render_inline(Component.new(variant: :dropzone, name: "f", multiple: true, directory: true,
                                             disabled: true, invalid: true))
                 .at_css('[data-slot="file-input-control"]')
          states = %w[multiple webkitdirectory disabled aria-invalid]

          assert_empty(states.select { |name| bare.key?(name) })
          assert_equal([true, "true", true, "true"],
                       [full.key?("multiple"), full["webkitdirectory"], full.key?("disabled"), full["aria-invalid"]])
        end

        def test_a_disabled_dropzone_wears_the_disabled_classes_and_an_enabled_one_does_not
          zone = lambda do |**given|
            render_inline(Component.new(variant: :dropzone, name: "f",
                                        **given)).at_css('[data-slot="file-input-dropzone"]')
          end

          assert_equal Style.css(:dropzone), zone.call["class"]
          assert_equal "#{Style.css(:dropzone)} #{Style.css(:dropzone_disabled)}", zone.call(disabled: true)["class"]
        end

        # The dropzone is named by the words it shows: its own, or the translated ones.
        def test_a_dropzone_shows_the_prompt_given_or_the_translated_one_and_is_refused_with_no_words_at_all
          own = render_inline(Component.new(variant: :dropzone, name: "f", prompt: "Drop the contract here"))
          default = render_inline(Component.new(variant: :dropzone, name: "f"))

          assert_includes own.text, "Drop the contract here"
          assert_includes default.text, I18n.t("poetry.file_input.prompt")
          I18n.backend.store_translations(:en, poetry: { file_input: { prompt: "" } })

          assert_raises(ArgumentError) { render_inline(Component.new(variant: :dropzone, name: "f")) }
          assert render_inline(Component.new(name: "f")).at_css('input[type="file"]'), "a plain input shows no prompt"
        ensure
          I18n.reload!
        end

        # -- rejections ---------------------------------------------------------------------

        FILE_DROP = "data-poetry--core--file-drop"
        FILE_INPUT = "data-poetry--core--file-input"
        # The words of a refused file's line in the alert list: each names its
        # file. The count's come in two forms, for a zone that takes one file
        # and for one that takes several.
        LINES = { "file-invalid-type" => "{name} is not an accepted file type",
                  "file-too-large" => "{name} is larger than {size}",
                  "file-too-small" => "{name} is smaller than {size}",
                  "too-many-files" => { "one" => "{name} was not added: at most 1 file",
                                        "other" => "{name} was not added: at most {count} files" },
                  "file-invalid" => "{name}: {reason}" }.freeze
        # The words under a refused file's name on its chip: the title names the file.
        CHIPS = { "file-invalid-type" => "Not an accepted file type",
                  "file-too-large" => "Larger than {size}",
                  "file-too-small" => "Smaller than {size}",
                  "too-many-files" => { "one" => "Not added: at most 1 file",
                                        "other" => "Not added: at most {count} files" },
                  "file-invalid" => "{reason}" }.freeze

        # A caller who says nothing of rejections gets the markup a dropzone
        # always rendered: the same bytes as one told :lines, with no value,
        # no template and no chip's words anywhere.
        def test_a_dropzone_told_nothing_of_rejections_renders_as_one_told_lines
          untold, told = [{}, { rejections: :lines }].map do |options|
            render_inline(Component.new(variant: :dropzone, name: "files[]", multiple: true, max_files: 2,
                                        **options)).to_html
          end

          assert_equal untold, told
          html = Nokogiri::HTML5.fragment(untold)
          root = html.at_css("[data-slot=file-input]")

          assert_equal %W[class data-slot data-variant data-component data-controller data-action
                          #{FILE_DROP}-multiple-value #{FILE_DROP}-max-files-value #{FILE_DROP}-paste-value
                          #{FILE_DROP}-overlay-value #{FILE_DROP}-directory-value #{FILE_DROP}-messages-value
                          #{FILE_INPUT}-multiple-value #{FILE_INPUT}-upload-value #{FILE_INPUT}-name-value
                          #{FILE_INPUT}-preview-value #{FILE_INPUT}-messages-value], root.keys
          assert_equal %W[data-slot role hidden class #{FILE_INPUT}-target],
                       html.at_css("[data-slot=file-input-errors]").keys
          assert_equal LINES, JSON.parse(root["#{FILE_DROP}-messages-value"])
        end

        def test_rejections_chips_tells_the_controller_and_hands_the_intake_the_chips_words
          root = render_inline(Component.new(variant: :dropzone, name: "files[]", multiple: true,
                                             rejections: :chips)).at_css("[data-slot=file-input]")

          assert_equal "chips", root["#{FILE_INPUT}-rejections-value"]
          assert_equal CHIPS, JSON.parse(root["#{FILE_DROP}-messages-value"])
          assert_equal %w[busy failed unavailable], JSON.parse(root["#{FILE_INPUT}-messages-value"]).keys.sort
        end

        def test_rejections_chips_puts_the_count_lines_two_templates_on_the_alert_list
          errors = render_inline(Component.new(variant: :dropzone, name: "f", rejections: :chips))
                   .at_css("[data-slot=file-input-errors]")

          assert_equal %W[data-slot role hidden class data-one data-other #{FILE_INPUT}-target], errors.keys
          assert_equal ["1 file was not added", "%{count} files were not added"], # rubocop:disable Style/FormatStringToken
                       errors.to_h.values_at("data-one", "data-other")
          assert_equal %w[alert errors], errors.to_h.values_at("role", "#{FILE_INPUT}-target")
          assert errors.key?("hidden"), "the list waits hidden for the first refused file"
          assert_empty errors.children
        end

        def test_the_chips_words_and_the_count_line_are_the_locales
          # Read first: words stored before the locale files load are lost when they do.
          assert_equal "Larger than {size}", I18n.t("poetry.file_input.rejected_chip.large")
          several = "%{count} fichiers refusés" # rubocop:disable Style/FormatStringToken
          I18n.backend.store_translations(:en, poetry: { file_input: {
                                            rejected_chip: { large: "Plus de {size}" },
                                            rejected_count: { one: "Un fichier refusé", other: several }
                                          } })
          doc = render_inline(Component.new(variant: :dropzone, name: "f", rejections: :chips))
          errors = doc.at_css("[data-slot=file-input-errors]")

          assert_equal ["Un fichier refusé", several], errors.to_h.values_at("data-one", "data-other")
          assert_equal "Plus de {size}",
                       JSON.parse(doc.at_css("[data-slot=file-input]")["#{FILE_DROP}-messages-value"])["file-too-large"]
        ensure
          I18n.reload!
        end

        # An app that translated the count's words before they had two forms
        # wrote one string under the key. It is handed to the intake whole,
        # for every count, and none of Poetry's words stand in for a form
        # the app never wrote.
        def test_the_counts_words_an_app_wrote_as_one_string_reach_the_intake_whole
          assert_equal LINES["too-many-files"], I18n.t("poetry.file_input.rejected.count").stringify_keys
          assert_equal CHIPS["too-many-files"], I18n.t("poetry.file_input.rejected_chip.count").stringify_keys
          I18n.backend.store_translations(:en, poetry: { file_input: {
                                            rejected: { count: "{name} : {count} fichiers au plus" },
                                            rejected_chip: { count: "{count} fichiers au plus" }
                                          } })
          lines, chips = %i[lines chips].map do |rejections|
            root = render_inline(Component.new(variant: :dropzone, name: "f", rejections: rejections))
                   .at_css("[data-slot=file-input]")
            JSON.parse(root["#{FILE_DROP}-messages-value"])
          end

          assert_equal LINES.merge("too-many-files" => "{name} : {count} fichiers au plus"), lines
          assert_equal CHIPS.merge("too-many-files" => "{count} fichiers au plus"), chips
        ensure
          I18n.reload!
        end

        # An app that writes the two forms has both handed on.
        def test_the_counts_two_forms_are_the_locales
          assert_equal %i[one other], I18n.t("poetry.file_input.rejected.count").keys
          I18n.backend.store_translations(:en, poetry: { file_input: { rejected: { count: {
                                            one: "{name} : un seul fichier", other: "{name} : {count} fichiers au plus"
                                          } } } })
          root = render_inline(Component.new(variant: :dropzone, name: "f")).at_css("[data-slot=file-input]")

          assert_equal({ "one" => "{name} : un seul fichier", "other" => "{name} : {count} fichiers au plus" },
                       JSON.parse(root["#{FILE_DROP}-messages-value"])["too-many-files"])
        ensure
          I18n.reload!
        end

        def test_rejections_is_a_closed_vocabulary_of_lines_and_chips
          assert_equal %i[lines chips], Component::REJECTION_MODES
          assert_raises(ArgumentError) { Component.new(name: "f", rejections: :keep) }
          assert_equal :lines, Component.new(name: "f").rejections
        end

        def test_the_plain_input_told_to_keep_refused_files_still_carries_no_javascript
          doc = render_inline(Component.new(name: "f", rejections: :chips))

          assert_equal "file", doc.at_css("input")["type"]
          assert_nil doc.at_css("[data-controller]")
        end

        def test_the_rule_for_agents_says_a_refused_file_is_never_posted_and_names_the_chips
          rule = Component::AGENT_RULES.find { |line| line.include?("max_files:") }

          assert_includes rule, "it is never posted"
          assert_includes rule, "rejections: :chips keeps it listed as a chip in an error state"
        end

        # -- previews -----------------------------------------------------------------------

        def test_the_default_preview_is_the_plain_control_named_document
          fragment = render_preview(:default, from: Preview)

          assert_equal %w[file document Document], fragment.at_css("input").to_h.values_at("type", "name", "aria-label")
          assert_nil fragment.at_css("[data-slot=file-input]")
        end

        def test_the_dropzone_preview_takes_several_attachments_of_any_kind
          fragment = render_preview(:dropzone, from: Preview)

          assert_equal ["attachments[]", nil, true, false], control(fragment)
          assert_equal [I18n.t("poetry.file_input.prompt"), "PNG, JPG or PDF, up to 10 MB each"], words(fragment)
          assert_equal({ "multiple" => "true", "paste" => "false", "overlay" => "false", "directory" => "false" },
                       values(fragment, FILE_DROP))
          assert_equal({ "multiple" => "true", "upload" => "none", "name" => "attachments[]", "preview" => "false" },
                       values(fragment, FILE_INPUT))
        end

        def test_the_custom_prompt_preview_takes_one_image_and_says_so_in_its_own_words
          fragment = render_preview(:dropzone_custom_prompt, from: Preview)

          assert_equal ["avatar", "image/*", false, false], control(fragment)
          assert_equal ["Drop your avatar here", "Square images look best"], words(fragment)
          assert_equal({ "accept" => "image/*", "multiple" => "false", "paste" => "false", "overlay" => "false",
                         "directory" => "false" }, values(fragment, FILE_DROP))
          assert_equal({ "multiple" => "false", "upload" => "none", "name" => "avatar", "preview" => "false" },
                       values(fragment, FILE_INPUT))
        end

        def test_the_disabled_preview_is_a_dimmed_zone_whose_input_is_disabled
          fragment = render_preview(:dropzone_disabled, from: Preview)

          assert_equal ["evidence", nil, false, true], control(fragment)
          assert_equal [I18n.t("poetry.file_input.prompt"), "Uploads are locked while the case is closed"],
                       words(fragment)
          assert_equal "#{Style.css(:dropzone)} #{Style.css(:dropzone_disabled)}",
                       fragment.at_css("[data-slot=file-input-dropzone]")["class"]
          assert_equal "evidence", values(fragment, FILE_INPUT)["name"]
        end

        def test_the_limits_preview_takes_four_images_or_pdfs_between_one_kilobyte_and_five_megabytes
          fragment = render_preview(:dropzone_limits, from: Preview)

          assert_equal ["receipts[]", "image/*,application/pdf", true, false], control(fragment)
          assert_equal [I18n.t("poetry.file_input.prompt"), "Up to four images or PDFs, 1 KB to 5 MB each"],
                       words(fragment)
          assert_equal({ "accept" => "image/*,application/pdf", "multiple" => "true", "max-files" => "4",
                         "max-size" => "5242880", "min-size" => "1024", "paste" => "false", "overlay" => "false",
                         "directory" => "false" }, values(fragment, FILE_DROP))
          assert_equal({ "multiple" => "true", "upload" => "none", "name" => "receipts[]", "preview" => "false" },
                       values(fragment, FILE_INPUT))
        end

        def test_the_direct_upload_preview_leaves_the_upload_to_rails_at_submit
          fragment = render_preview(:dropzone_direct_upload, from: Preview)

          assert_equal ["documents[]", nil, true, false], control(fragment)
          assert_equal DIRECT, fragment.at_css("[data-slot=file-input-control]")["data-direct-upload-url"]
          assert_equal [I18n.t("poetry.file_input.prompt"), "Files upload when the form is submitted"], words(fragment)
          assert_equal({ "multiple" => "true", "upload" => "on_submit", "name" => "documents[]", "url" => DIRECT,
                         "preview" => "false" }, values(fragment, FILE_INPUT))
        end

        def test_the_immediate_preview_uploads_each_photo_as_it_lands_with_a_thumbnail
          fragment = render_preview(:dropzone_immediate, from: Preview)

          assert_equal ["photos[]", "image/*", true, false], control(fragment)
          assert_nil fragment.at_css("[data-slot=file-input-control]")["data-direct-upload-url"]
          assert_equal [I18n.t("poetry.file_input.prompt"), "Each photo uploads as it lands, up to 10 MB"],
                       words(fragment)
          assert_equal({ "accept" => "image/*", "multiple" => "true", "max-size" => "10485760", "paste" => "false",
                         "overlay" => "false", "directory" => "false" }, values(fragment, FILE_DROP))
          assert_equal({ "multiple" => "true", "upload" => "immediate", "name" => "photos[]", "url" => DIRECT,
                         "preview" => "true" }, values(fragment, FILE_INPUT))
        end

        def test_the_overlay_preview_takes_a_drop_anywhere_on_the_page_and_a_paste
          fragment = render_preview(:dropzone_overlay, from: Preview)

          assert_equal ["attachments[]", nil, true, false], control(fragment)
          assert_equal ["Drop files anywhere on the page", "Or paste a screenshot"], words(fragment)
          assert_equal I18n.t("poetry.file_input.overlay"), fragment.at_css("[data-slot=file-input-overlay]").text.strip
          assert_equal({ "multiple" => "true", "paste" => "true", "overlay" => "true", "directory" => "false" },
                       values(fragment, FILE_DROP))
          assert_equal({ "multiple" => "true", "upload" => "none", "name" => "attachments[]", "preview" => "false" },
                       values(fragment, FILE_INPUT))
        end

        def test_the_rejection_chips_preview_takes_two_images_and_keeps_a_refused_file_listed
          fragment = render_preview(:dropzone_rejection_chips, from: Preview)

          assert_equal ["photos[]", "image/*", true, false], control(fragment)
          assert_equal [I18n.t("poetry.file_input.prompt"), "Up to two images, 5 MB each"], words(fragment)
          assert_equal({ "accept" => "image/*", "multiple" => "true", "max-files" => "2", "max-size" => "5242880",
                         "paste" => "false", "overlay" => "false", "directory" => "false" },
                       values(fragment, FILE_DROP))
          assert_equal({ "multiple" => "true", "upload" => "none", "name" => "photos[]", "preview" => "true",
                         "rejections" => "chips" }, values(fragment, FILE_INPUT))
          assert_equal "1 file was not added", fragment.at_css("[data-slot=file-input-errors]")["data-one"]
        end

        private

        # The dropzone's native input as a preview shows it: its name, what
        # it accepts, whether it takes several and whether it is disabled.
        def control(fragment)
          input = fragment.at_css("[data-slot=file-input-control]")

          [input["name"], input["accept"], input.key?("multiple"), input.key?("disabled")]
        end

        # The words a person reads in the zone: the prompt, then the hint.
        def words(fragment)
          fragment.css("[data-slot=file-input-prompt], [data-slot=file-input-hint]").map(&:text)
        end

        # The values one of the root's two controllers is given, by their
        # short names; the translated messages are held by their own tests.
        def values(fragment, prefix)
          given = fragment.at_css("[data-slot=file-input]").to_h.select do |name, _value|
            name.start_with?("#{prefix}-") && name.end_with?("-value")
          end

          given.transform_keys { |name| name.delete_prefix("#{prefix}-").delete_suffix("-value") }.except("messages")
        end
      end
    end
  end
end
