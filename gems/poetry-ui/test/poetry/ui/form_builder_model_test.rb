# frozen_string_literal: true

require "test_helper"
require_relative "../../support/attachment_validators"

module Poetry
  module Ui
    # What the builder reads off the object behind a form: its
    # associations, its errors, which attributes it requires, and the
    # limits on its attachments. And what it does with no object at all.
    class FormBuilderModelTest < ActiveSupport::TestCase
      Company = Struct.new(:id, :name)
      Reflection = Struct.new(:macro, :klass, :foreign_key, keyword_init: true)

      class Companies
        def self.all = [Company.new(1, "Initech"), Company.new(2, "Acme")]
      end

      class Job
        include ActiveModel::Model

        attr_accessor :company_id, :boss_id, :sponsor_id, :team_ids, :nick, :title

        REFLECTIONS = {
          company: Reflection.new(macro: :belongs_to, klass: Companies, foreign_key: "company_id"),
          employer: Reflection.new(macro: :belongs_to, klass: Companies, foreign_key: "boss_id"),
          # A reflection that names no foreign key: the key is the association's name and _id.
          sponsor: Struct.new(:macro, :klass).new(:belongs_to, Companies),
          teams: Reflection.new(macro: :has_many, klass: Companies),
          badge: Reflection.new(macro: :has_one, klass: Companies)
        }.freeze

        def self.model_name = ActiveModel::Name.new(self, nil, "Job")
        def self.reflect_on_association(name) = REFLECTIONS[name]
      end

      # -- associations --------------------------------------------------------

      def test_a_belongs_to_is_a_combobox_of_the_classs_records_by_name_on_the_foreign_key
        doc = form("<%= form.association(:company) %>", model: Job.new(company_id: 2))

        assert_equal [%w[1 Initech], %w[2 Acme]], options(doc, "job[company_id]")
        assert doc.at_css('[data-slot="combobox"] select option[value="2"][selected]')
      end

      def test_the_foreign_key_is_the_reflections_own_or_the_associations_name_and_id
        doc = form("<%= form.association(:employer) %><%= form.association(:sponsor) %>", model: Job.new)

        assert_equal(%w[job[boss_id] job[sponsor_id]], doc.css("select").map { |select| select["name"] })
      end

      def test_as_picks_another_control_for_a_belongs_to
        doc = form("<%= form.association(:company, as: :select) %>", model: Job.new)

        assert doc.at_css('[data-slot="select"] select[name="job[company_id]"]')
        assert_nil doc.at_css('[data-slot="combobox"]')
      end

      def test_a_record_is_labelled_by_its_to_label_its_name_its_title_or_its_text
        records = [Struct.new(:id, :name, :to_label).new(1, "Initech", "Initech Inc."), Company.new(2, "Acme"),
                   Struct.new(:id, :title).new(3, "Globex"), Struct.new(:id) { def to_s = "Plain #{id}" }.new(4)]
        doc = form("<%= form.association(:company, collection: records) %>", model: Job.new, records: records)

        assert_equal [["", ""], ["1", "Initech Inc."], %w[2 Acme], %w[3 Globex], ["4", "Plain 4"]],
                     options(doc, "job[company_id]")
      end

      def test_a_has_many_is_a_checkbox_group_or_a_combobox_of_many_on_the_ids
        doc = form("<%= form.association(:teams) %><%= form.association(:teams, as: :combobox) %>",
                   model: Job.new(team_ids: [2]))
        combobox = doc.at_css('[data-slot="combobox"] select')

        assert_equal(%w[1 2], doc.css('input[type="checkbox"][name="job[team_ids][]"]').map { |box| box["value"] })
        assert_equal(%w[Initech Acme], doc.css('label[data-slot="label"]').map { |label| label.text.strip })
        assert_equal ["job[team_ids][]", true], [combobox["name"], combobox.key?("multiple")]
        assert_equal(%w[2], combobox.css("option[selected]").map { |option| option["value"] })
      end

      def test_an_association_that_has_no_control_is_refused_by_name
        refusals = {
          "<%= form.association(:ghost) %>" => "no association :ghost on #{Job}",
          "<%= form.association(:badge) %>" =>
            "has_one associations have no form control (build the record and use fields_for)",
          "<%= form.association(:teams, as: :select) %>" =>
            "collection associations need a multi-value control (:checkbox_group or :combobox)",
          "<%= form.association(:teams, as: :radio_group) %>" =>
            "collection associations need a multi-value control (:checkbox_group or :combobox)"
        }
        refusals.each do |erb, message|
          error = assert_raises(ActionView::Template::Error) { form(erb, model: Job.new) }

          assert_equal [message, ArgumentError], [error.message, error.cause.class]
        end
      end

      def test_a_class_that_reflects_on_nothing_has_no_association
        error = assert_raises(ActionView::Template::Error) { form("<%= form.association(:company) %>", model: Plain.new) }

        assert_equal "no association :company on #{Plain}", error.message
      end

      # -- errors ----------------------------------------------------------------

      def test_the_first_of_an_attributes_errors_is_the_one_shown
        job = Job.new
        job.errors.add(:nick, "is taken")
        job.errors.add(:nick, "is rude")

        assert_equal ["Nick is taken"], errors_shown(form("<%= form.field(:nick) %>", model: job))
      end

      def test_an_id_fields_own_error_comes_before_its_associations
        job = Job.new
        job.errors.add(:company, "must exist")
        job.errors.add(:company_id, "is unknown")

        assert_equal ["Company is unknown"], errors_shown(form("<%= form.field(:company_id) %>", model: job))
      end

      def test_an_id_field_reads_its_associations_errors_by_one_name_then_by_many_and_shows_the_first
        job = Job.new
        [[:company, "must exist"], [:company, "is closed"], [:teams, "are too many"], [:teams, "are odd"],
         [:sponsor, "is broke"], [:sponsors, "are gone"]].each { |name, message| job.errors.add(name, message) }
        doc = form("<%= form.field(:company_id) %><%= form.field(:team_ids) %><%= form.field(:sponsor_id) %>",
                   model: job)

        assert_equal ["Company must exist", "Teams are too many", "Sponsor is broke"], errors_shown(doc)
      end

      def test_an_error_somewhere_else_on_the_model_is_no_error_of_an_id_field
        job = Job.new
        job.errors.add(:title, "is blank")
        doc = form("<%= form.field(:company_id) %><%= form.field(:team_ids) %>", model: job)

        assert_empty errors_shown(doc)
        assert_equal(%w[false false], doc.css('[data-slot="field"]').map { |field| field["data-invalid"] })
      end

      # -- required ----------------------------------------------------------------

      class Policy
        include ActiveModel::Model

        attr_accessor :slug, :for_new, :for_saved, :unless_draft, :saved

        validates :slug, length: { maximum: 10 }
        validates :for_new, presence: true, on: :create
        validates :for_saved, presence: true, on: :update
        validates :unless_draft, presence: true, unless: -> { false }

        def self.model_name = ActiveModel::Name.new(self, nil, "Policy")
        def persisted? = saved
      end

      # A form object with validations and nothing else: it has no persisted?.
      class Signup
        include ActiveModel::Validations

        attr_accessor :email

        validates :email, presence: true
      end

      FIELDS = "<%= form.field(:slug) %><%= form.field(:for_new) %><%= form.field(:for_saved) %>" \
               "<%= form.field(:unless_draft) %>"

      def test_only_presence_with_no_condition_in_the_records_own_context_requires
        fresh = form(FIELDS, model: Policy.new)
        saved = form(FIELDS, model: Policy.new(saved: true), method: :patch)

        assert_equal %w[policy_for_new], required_in(fresh), "a new record is in the create context"
        assert_equal %w[policy_for_saved], required_in(saved), "a saved one in the update context"
      end

      def test_a_form_object_that_knows_nothing_of_persistence_is_read_as_new
        doc = form("<%= form.field(:email) %>", model: Signup.new, scope: :signup)

        assert_equal %w[signup_email], required_in(doc)
      end

      # f.input(required:) decides for the one control it renders. The
      # next control, and the same attribute rendered again, are read from
      # the validators.
      def test_required_given_to_one_input_decides_for_that_input_alone
        doc = form("<%= form.input(:for_new, required: false) %><%= form.input(:slug, required: true) %>" \
                   "<%= form.field(:for_new) %><%= form.field(:slug) %>", model: Policy.new)

        assert_equal([nil, "true", "true", nil],
                     doc.css("input:not([type=hidden])").map { |input| input["aria-required"] })
      end

      # -- no model at all ---------------------------------------------------------------

      def test_a_form_with_no_model_requires_nothing_shows_no_error_and_limits_no_file
        doc = form("<%= form.field(:email) %><%= form.file_input(:avatar, variant: :dropzone) %>",
                   model: false, scope: :session)

        assert_empty required_in(doc)
        assert_empty errors_shown(doc)
        assert_equal(%w[false false], doc.css('[data-slot="field"]').map { |field| field["data-invalid"] })
        assert_equal "session[avatar]", doc.at_css('input[type="file"]')["name"]
      end

      # -- attachment limits ----------------------------------------------------------------

      class Folder
        include ActiveModel::Model

        attr_accessor :icons, :reports, :clips, :drafts, :loose, :notes, :memos, :scans, :odd

        validates_with ActiveStorageValidations::ContentTypeValidator, attributes: [:icons],
                                                                       with: "image/png", in: [:png, "jpg"]
        validates_with ActiveStorageValidations::ContentTypeValidator, attributes: [:reports],
                                                                       with: [%r{\Aapplication/pdf\z}, "text/csv"]
        validates_with ActiveStorageValidations::SizeValidator, attributes: [:icons],
                                                                less_than_or_equal_to: 500, greater_than: 10
        validates_with ActiveStorageValidations::SizeValidator, attributes: [:reports], between: 10...100
        validates_with ActiveStorageValidations::SizeValidator, attributes: [:clips], between: (..100)
        validates_with ActiveStorageValidations::SizeValidator, attributes: [:drafts], between: (10..)
        validates_with ActiveStorageValidations::SizeValidator, attributes: [:loose],
                                                                less_than: -> { 5 }, greater_than: -> { 1 },
                                                                less_than_or_equal_to: :cap,
                                                                greater_than_or_equal_to: :floor
        validates_with ActiveStorageValidations::LimitValidator, attributes: [:loose], max: -> { 3 }
        validates_with ActiveStorageValidations::ContentTypeValidator, attributes: [:odd], with: /pdf/
        validates_with ActiveStorageValidations::SizeValidator, attributes: [:odd], between: -> { 1..2 }
        # Two validators of a kind on one attribute, each saying what the other leaves out.
        validates_with ActiveStorageValidations::SizeValidator, attributes: [:notes], greater_than_or_equal_to: 10
        validates_with ActiveStorageValidations::SizeValidator,
                       attributes: [:notes], less_than_or_equal_to: 500, greater_than_or_equal_to: 20
        validates_with ActiveStorageValidations::SizeValidator, attributes: [:memos], less_than_or_equal_to: 500
        validates_with ActiveStorageValidations::SizeValidator,
                       attributes: [:memos], less_than_or_equal_to: 900, greater_than_or_equal_to: 20
        validates_with ActiveStorageValidations::SizeValidator, attributes: [:scans], between: 10..100
        validates_with ActiveStorageValidations::LimitValidator, attributes: [:notes], max: -> { 3 }
        validates_with ActiveStorageValidations::LimitValidator, attributes: [:notes], max: 4

        def self.model_name = ActiveModel::Name.new(self, nil, "Folder")
      end

      def test_content_types_are_read_from_with_and_in_each_once_and_a_bare_extension_by_the_type_it_names
        assert_equal "image/png,image/jpeg", limits_of(:icons)["accept"]
      end

      def test_a_pattern_that_is_not_one_whole_family_of_types_is_left_out
        assert_equal "text/csv", limits_of(:reports)["accept"]
      end

      def test_a_size_bound_that_leaves_its_own_number_out_moves_by_one_byte
        assert_equal({ "max-size" => "500", "min-size" => "11" }, limits_of(:icons).slice("max-size", "min-size"))
        assert_equal({ "max-size" => "99", "min-size" => "10" }, limits_of(:reports).slice("max-size", "min-size"))
        assert_equal({ "max-size" => "100", "min-size" => "10" }, limits_of(:scans), "a range that holds its end")
      end

      # The first validator to give a bound a number decides it; one that
      # gives it none leaves it to the next.
      def test_each_bound_is_the_first_number_a_validator_gives_it
        assert_equal({ "max-size" => "500", "min-size" => "10", "max-files" => "4" }, limits_of(:notes))
        assert_equal({ "max-size" => "500", "min-size" => "20" }, limits_of(:memos))
      end

      def test_a_bound_that_is_no_number_and_a_range_with_an_open_end_are_no_limit
        %i[clips drafts loose odd].each { |attribute| assert_empty limits_of(attribute), attribute.to_s }
      end

      private

      class Plain
        include ActiveModel::Model

        attr_accessor :company_id
      end

      # The parsed markup of a form for the model, whose body is this ERB.
      def form(erb, model:, scope: nil, method: nil, **locals)
        named = { scope: scope, method: method }.compact.map { |key, value| ", #{key}: #{value.inspect}" }.join
        opening = %(<%= form_with(model: model, url: "/x", builder: Poetry::Ui::FormBuilder#{named}) do |form| %>)
        html = ApplicationController.renderer.render(inline: "#{opening}#{erb}<% end %>",
                                                     locals: { model: model, **locals }, layout: false)
        Nokogiri::HTML5.fragment(html)
      end

      # The options of the native select with this name, as [value, text].
      def options(doc, name)
        doc.css(%(select[name="#{name}"] option)).map { |option| [option["value"], option.text] }
      end

      # Every error a form shows, in order.
      def errors_shown(doc)
        doc.css('[data-slot="field-error"]').map { |error| error.text.strip }
      end

      # The ids of the controls a form marks as required.
      def required_in(doc)
        doc.css('[aria-required="true"]').map { |control| control["id"] }
      end

      # The limits a drop zone for the attribute carries, by name.
      def limits_of(attribute)
        doc = form("<%= form.file_input(:#{attribute}, variant: :dropzone) %>", model: Folder.new)
        prefix = "data-poetry--core--file-drop-"
        doc.at_css('[data-slot="file-input"]').to_h.filter_map do |name, value|
          [name.delete_prefix(prefix).delete_suffix("-value"), value] if name.match?(/#{prefix}(accept|m(ax|in)-)/)
        end.to_h
      end
    end
  end
end
