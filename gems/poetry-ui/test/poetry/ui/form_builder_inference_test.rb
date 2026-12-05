# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    # What f.input reads from a model: the control an attribute gets, the
    # attributes its validators become, and the keys labels, hints and
    # placeholders are looked up under.
    class FormBuilderInferenceTest < ActiveSupport::TestCase
      # A model with typed attributes, as a database-backed one has.
      class Product
        include ActiveModel::Model
        include ActiveModel::Attributes

        attribute :name, :string
        attribute :sku, :string
        attribute :pin, :string
        attribute :slug, :string
        attribute :notes, :string
        attribute :zip, :string
        attribute :email_count, :integer
        attribute :stock, :integer
        attribute :weight, :integer
        attribute :rating, :float
        attribute :discount, :float
        attribute :price, :decimal
        attribute :units, :decimal
        attribute :launched_on, :date

        validates :sku, length: { minimum: 3, maximum: 12 }
        validates :pin, length: { is: 6 }
        validates :slug, length: { maximum: :longest_slug }
        validates :notes, length: { minimum: 10 }
        validates :zip, numericality: { greater_than: 3 }
        validates :stock, numericality: { greater_than: 0, less_than: 100, only_integer: true }
        validates :rating, numericality: { greater_than: 0, less_than: 5 }
        validates :discount, numericality: { greater_than_or_equal_to: -> { 0 }, less_than: :rating,
                                             only_integer: -> { false } }
        validates :launched_on, length: { maximum: 10 }
        validates :units, numericality: { only_integer: true }

        def longest_slug = 40
      end

      # A model with an enum, as ActiveRecord declares one: on the class.
      class Order
        include ActiveModel::Model

        attr_accessor :status, :reference

        def self.defined_enums = { "status" => { "pending_review" => 0, "shipped" => 1 } }
      end

      # One attribute for each way an uploader names itself on a model.
      class Upload
        include ActiveModel::Model

        attr_accessor :cover, :scans, :avatar, :logo, :title

        def cover_attachment = nil
        def scans_attachments = []
        def avatar_attacher = nil
        def remote_logo_url = nil
      end

      # A class that answers for its attribute types and knows none.
      class Untyped
        include ActiveModel::Model

        attr_accessor :phone, :nickname

        def self.type_for_attribute(_name) = nil
      end

      # A form object that is no ActiveModel: its class alone names it.
      class Bare
        attr_accessor :email

        def self.model_name = ActiveModel::Name.new(self, nil, "Bare")
      end

      class Lead
        include ActiveModel::Model

        attr_accessor :email, :nickname

        def self.model_name = ActiveModel::Name.new(self, nil, "Lead")
      end

      # A model that takes nested records for its leads.
      class Team
        include ActiveModel::Model

        def self.model_name = ActiveModel::Name.new(self, nil, "Team")
        def leads = [Lead.new]
        def leads_attributes=(_given); end
      end

      def test_an_enum_is_a_select_of_its_keys_and_the_models_other_attributes_are_not
        doc = form("<%= form.input(:status) %><%= form.input(:reference) %>", model: Order.new(status: "shipped"))
        options = doc.css('select[name="poetry_ui_form_builder_inference_test_order[status]"] option')

        assert_equal(["Pending review", "Shipped"], options.map(&:text).reject(&:empty?))
        assert_equal(%w[pending_review shipped], options.map { |option| option["value"] }.reject(&:empty?))
        assert options.find { |option| option["value"] == "shipped" }.key?("selected")
        assert_equal "text", doc.at_css('input[name$="[reference]"]')["type"]
      end

      def test_as_enum_asks_for_the_select_and_refuses_an_attribute_that_is_no_enum
        doc = form("<%= form.input(:status, as: :enum, hint: \"Where it is.\") %>", model: Order.new)

        assert doc.at_css('select[name$="[status]"] option[value="pending_review"]')
        assert_equal "Where it is.", doc.at_css('[data-slot="field-description"]').text
        error = assert_raises(ActionView::Template::Error) do
          form("<%= form.input(:reference, as: :enum) %>", model: Order.new)
        end

        assert_equal "as: :enum needs a model with an enum named :reference", error.message
        assert_kind_of ArgumentError, error.cause
      end

      def test_each_way_an_uploader_names_itself_makes_a_file_input
        doc = form("<%= form.input(:cover) %><%= form.input(:scans) %><%= form.input(:avatar) %>" \
                   "<%= form.input(:logo) %><%= form.input(:title) %>", model: Upload.new)
        types = %w[cover scans avatar logo title].to_h { |name| [name, doc.at_css("input[name$='[#{name}]']")["type"]] }

        assert_equal({ "cover" => "file", "scans" => "file", "avatar" => "file", "logo" => "file", "title" => "text" },
                     types)
      end

      # The name of a number is no hint: an integer called email_count is a number.
      def test_a_name_is_read_only_where_the_column_is_a_string_or_has_no_type
        doc = form("<%= form.input(:email_count) %><%= form.input(:name) %>", model: Product.new)

        assert_equal "number", doc.at_css('input[name$="[email_count]"]')["type"]
        assert_equal "text", doc.at_css('input[name$="[name]"]')["type"]
        untyped = form("<%= form.input(:phone) %><%= form.input(:nickname) %>", model: Untyped.new)

        assert_equal "tel", untyped.at_css('input[name$="[phone]"]')["type"], "no type: the name decides"
        assert_equal "text", untyped.at_css('input[name$="[nickname]"]')["type"]
      end

      def test_a_length_validator_becomes_maxlength_and_minlength
        doc = form("<%= form.input(:sku) %><%= form.input(:pin) %><%= form.input(:notes) %>", model: Product.new)
        lengths = %w[sku pin notes].to_h do |name|
          input = doc.at_css("input[name$='[#{name}]']")
          [name, [input["minlength"], input["maxlength"]]]
        end

        assert_equal({ "sku" => %w[3 12], "pin" => %w[6 6], "notes" => ["10", nil] }, lengths)
      end

      # A bound may be a method's name or a Proc, which only a record can
      # answer. The form writes no attribute for it.
      def test_a_bound_the_model_works_out_for_each_record_is_no_attribute
        doc = form("<%= form.input(:slug) %><%= form.input(:discount) %>", model: Product.new)
        slug = doc.at_css('input[name$="[slug]"]')
        discount = doc.at_css('input[type="number"][name$="[discount]"]')

        assert_nil slug["maxlength"]
        assert_equal [nil, nil], [discount["min"], discount["max"]]
      end

      def test_a_numericality_validator_becomes_min_and_max
        doc = form("<%= form.input(:stock) %><%= form.input(:rating) %><%= form.input(:weight) %>", model: Product.new)
        bounds = %w[stock rating weight].to_h do |name|
          input = doc.at_css("input[type='number'][name$='[#{name}]']")
          [name, [input["min"], input["max"]]]
        end

        assert_equal({ "stock" => %w[1 99], "rating" => %w[0 5], "weight" => [nil, nil] }, bounds,
                     "where only integers pass, greater_than and less_than fold to the next integer")
      end

      # A number field's own step of 1 would refuse 9.99 in the browser.
      def test_a_column_that_holds_fractions_takes_any_fraction_unless_only_integers_pass
        doc = form("<%= form.input(:price) %><%= form.input(:rating) %><%= form.input(:weight) %>" \
                   "<%= form.input(:units) %><%= form.input(:discount, step: 0.05) %>", model: Product.new(price: 9.99))
        steps = doc.css('input[type="number"]').to_h { |input| [input["name"][/\[(\w+)\]/, 1], input["step"]] }

        assert_equal({ "price" => "any", "rating" => "any", "weight" => "1", "units" => "1", "discount" => "0.05" },
                     steps)
        assert_equal "9.99", doc.at_css('input[type="number"][name$="[price]"]')["value"]
      end

      def test_a_validator_is_read_only_for_the_control_it_can_bound
        doc = form("<%= form.input(:launched_on) %><%= form.input(:zip) %>", model: Product.new)

        assert_empty doc.css("[maxlength]"), "a length is nothing to a date field"
        assert_nil doc.at_css('input[name$="[zip]"]')["min"], "a text input has no min"
      end

      def test_a_label_is_looked_up_under_the_form_and_then_under_the_model
        translations = { helpers: { label: { prospect: { nickname: "By the form" },
                                             lead: { email: "By the model", nickname: "Not this one" } } } }
        doc = translated(translations) do
          form("<%= form.field(:email) %><%= form.field(:nickname) %>", model: Lead.new, scope: :prospect)
        end

        assert_equal ["By the model", "By the form"], labels(doc)
      end

      # A form with no name has no key of its own. A model named like one
      # of its fields has translations under that word, and they are a
      # Hash, not a label.
      def test_a_form_with_no_name_looks_no_label_up
        translations = { helpers: { label: { lead: { email: "A lead's email" } } } }
        doc = translated(translations) { form("<%= form.field(:lead) %>", model: false) }

        assert_equal "Lead", doc.at_css("label").text.strip
        assert_equal "lead", doc.at_css("input:not([type=hidden])")["name"]
      end

      # Rails folds the index of a nested record out of the key, and so does the builder.
      def test_a_nested_records_label_is_looked_up_under_the_parent_and_the_association
        nested = "<%= form.fields_for(:leads, model.leads) do |lead| %><%= lead.field(:email) %><% end %>"
        doc = translated(helpers: { label: { team: { leads: { email: "A member's email" } } } }) do
          form(nested, model: Team.new)
        end

        assert_equal ["A member's email"], labels(doc)
        assert_equal "team[leads_attributes][0][email]", doc.at_css("input:not([type=hidden])")["name"]
      end

      def test_labels_hints_and_placeholders_fall_back_to_the_defaults_of_every_model
        translations = { poetry_form: { labels: { defaults: { nickname: "Handle" }, lead: { email: "Work email" } },
                                        hints: { defaults: { nickname: "Shown to everyone." } },
                                        placeholders: { defaults: { nickname: "ada" } } } }
        doc = translated(translations) do
          form("<%= form.field(:email) %><%= form.field(:nickname) %>", model: Lead.new)
        end

        assert_equal ["Work email", "Handle"], labels(doc)
        assert_equal "Shown to everyone.", doc.at_css('[data-slot="field-description"]').text
        assert_equal "ada", doc.at_css('input[name="lead[nickname]"]')["placeholder"]
      end

      def test_a_form_object_whose_class_alone_names_it_is_read_like_a_model
        translations = { helpers: { label: { bare: { email: "Rails' key" } } },
                         poetry_form: { hints: { bare: { email: "Poetry's key" } } } }
        doc = translated(translations) { form("<%= form.field(:email) %>", model: Bare.new, scope: :signup) }

        assert_equal "Rails' key", doc.at_css("label").text.strip
        assert_equal "Poetry's key", doc.at_css('[data-slot="field-description"]').text
        assert_equal "signup[email]", doc.at_css("input:not([type=hidden])")["name"]
      end

      private

      # The parsed markup of a form for the model, whose body is this ERB.
      def form(erb, model:, **options)
        named = options.map { |key, value| ", #{key}: #{value.inspect}" }.join
        opening = %(<%= form_with(model: model, url: "/x", builder: Poetry::Ui::FormBuilder#{named}) do |form| %>)
        html = ApplicationController.renderer.render(inline: "#{opening}#{erb}<% end %>", locals: { model: model },
                                                     layout: false)
        Nokogiri::HTML5.fragment(html)
      end

      # The text of every label, in order.
      def labels(doc)
        doc.css("label").map { |label| label.text.strip }
      end

      # Runs the block with these English translations in place.
      def translated(translations)
        I18n.backend.store_translations(:en, translations)
        yield
      ensure
        I18n.reload!
      end
    end
  end
end
