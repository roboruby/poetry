# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    # The broadcasts over stand-ins: a model that opts in, an attachment
    # on it, a channel that records what it is told. The Active Storage
    # hooks themselves bind through load hooks the dummy host never runs.
    class AttachmentBroadcastsTest < ActiveSupport::TestCase
      class Post
        include Poetry::Ui::AttachmentBroadcasts
      end

      class Album < Post; end

      Attachment = Struct.new(:id, :name, :record, :blob, keyword_init: true)
      Blob = Struct.new(:attachments, keyword_init: true)

      class Channel
        attr_reader :sent

        def initialize
          @sent = []
        end

        def broadcast_replace_to(stream, target:, html:)
          @sent << [stream, target, html]
        end
      end

      setup do
        AttachmentBroadcasts.reset!
        AttachmentBroadcasts.renderer = ->(attachment, variant) { "<div>#{attachment.name}:#{variant}</div>" }
      end

      teardown { AttachmentBroadcasts.reset! }

      def test_a_registered_attribute_broadcasts_a_replace_on_the_record_stream
        Post.broadcasts_attachment_updates_for :photos, :cover, variant: :thumb
        channel = Channel.new
        post = Post.new

        assert AttachmentBroadcasts.broadcast(Attachment.new(id: 9, name: "photos", record: post), channel: channel)
        assert_equal [[[post, :attachments], "poetry_attachment_9", "<div>photos:thumb</div>"]], channel.sent
      end

      def test_an_attribute_not_registered_and_a_record_not_opted_in_broadcast_nothing
        Post.broadcasts_attachment_updates_for :photos
        channel = Channel.new

        refute AttachmentBroadcasts.broadcast(Attachment.new(id: 1, name: "cover", record: Post.new), channel: channel)
        refute AttachmentBroadcasts.broadcast(Attachment.new(id: 2, name: "photos", record: Object.new),
                                              channel: channel)
        refute AttachmentBroadcasts.broadcast(Attachment.new(id: 3, name: "photos", record: Post.new), channel: nil)
        assert_empty channel.sent
      end

      def test_a_custom_stream_and_a_subclass_inherit_the_registration
        Post.broadcasts_attachment_updates_for :photos, to: ->(record) { ["gallery", record.class.name] }
        channel = Channel.new

        assert AttachmentBroadcasts.broadcast(Attachment.new(id: 4, name: :photos, record: Album.new), channel: channel)
        assert_equal ["gallery", "Poetry::Ui::AttachmentBroadcastsTest::Album"], channel.sent.first.first
      end

      # A model opts in one attribute per call: the second call adds to the
      # first (the walk found photos silently dropped by a later documents
      # call), each attribute keeping its own variant.
      def test_later_opt_ins_add_to_a_model_s_registrations
        Post.broadcasts_attachment_updates_for :photos, variant: :thumb
        Post.broadcasts_attachment_updates_for :documents
        channel = Channel.new
        post = Post.new

        assert AttachmentBroadcasts.broadcast(Attachment.new(id: 5, name: "photos", record: post), channel: channel)
        assert AttachmentBroadcasts.broadcast(Attachment.new(id: 6, name: "documents", record: post), channel: channel)
        assert_equal ["<div>photos:thumb</div>", "<div>documents:</div>"], channel.sent.map(&:last)
      end

      def test_a_blob_broadcasts_every_attachment_it_has
        Post.broadcasts_attachment_updates_for :photos
        channel = Channel.new
        post = Post.new
        blob = Blob.new(attachments: [Attachment.new(id: 1, name: "photos", record: post),
                                      Attachment.new(id: 2, name: "photos", record: post)])
        AttachmentBroadcasts.broadcast_blob(blob, channel: channel)

        assert_equal(%w[poetry_attachment_1 poetry_attachment_2], channel.sent.map { |entry| entry[1] })
      end

      # The hooks run inside Active Storage's commits and jobs: a chip that
      # cannot render must not fail an analysis.
      def test_a_failing_render_is_logged_never_raised
        Post.broadcasts_attachment_updates_for :photos
        AttachmentBroadcasts.renderer = ->(*) { raise ArgumentError, "no route" }
        channel = Channel.new

        assert_nil AttachmentBroadcasts.broadcast(Attachment.new(id: 7, name: "photos", record: Post.new),
                                                  channel: channel)
        assert_empty channel.sent
      end

      # The chips render through a controller defined inside the host, so a
      # representation's URL resolves; ActionController::Base has no routes.
      def test_the_rendering_controller_carries_the_app_s_routes
        controller = AttachmentBroadcasts.rendering_controller

        assert_operator controller, :<, ActionController::Base
        assert_includes controller.ancestors, Rails.application.routes.url_helpers
        assert_same controller, AttachmentBroadcasts.rendering_controller
        assert_equal "Poetry::Ui::AttachmentBroadcasts::Renderer", controller.name
      end

      def test_the_hooks_install_once
        Post.broadcasts_attachment_updates_for :photos

        refute AttachmentBroadcasts.install!, "the first opt-in installed the hooks"

        Album.broadcasts_attachment_updates_for :cover

        refute AttachmentBroadcasts.install!
        AttachmentBroadcasts.reset!

        assert AttachmentBroadcasts.install!
      end

      # -- what an opt-in keeps, and for whom ------------------------------------

      def test_an_opt_in_hands_back_what_a_record_of_the_model_then_finds
        registration = Post.broadcasts_attachment_updates_for "photos", variant: :thumb

        assert_equal :thumb, registration.variant
        assert_same registration, AttachmentBroadcasts.registration_for(Post.new, :photos)
        assert_nil AttachmentBroadcasts.registration_for(Post.new, :cover)
      end

      def test_a_model_with_no_name_shares_its_opt_in_with_no_other
        nameless = Class.new { include Poetry::Ui::AttachmentBroadcasts }
        nameless.broadcasts_attachment_updates_for :photos

        assert_nil AttachmentBroadcasts.registration_for(Class.new.new, :photos)
      end

      def test_reset_forgets_every_opt_in_and_the_renderer_given
        given = AttachmentBroadcasts.renderer
        Post.broadcasts_attachment_updates_for :photos
        AttachmentBroadcasts.reset!

        assert_nil AttachmentBroadcasts.registration_for(Post.new, :photos)
        refute_same given, AttachmentBroadcasts.renderer
        assert_respond_to AttachmentBroadcasts.renderer, :call
      end

      # -- nothing to say, and something gone wrong ----------------------------------

      def test_with_nothing_to_broadcast_nothing_is_sent_and_nothing_is_reported
        Post.broadcasts_attachment_updates_for :photos
        channel = Channel.new
        post = Post.new
        reported = errors_reported do
          AttachmentBroadcasts.broadcast(Attachment.new(id: 1, name: "photos", record: post), channel: nil)
          AttachmentBroadcasts.broadcast(Struct.new(:id, :name).new(2, "photos"), channel: channel)
          AttachmentBroadcasts.broadcast(Attachment.new(id: 3, name: "photos", record: nil), channel: channel)
          AttachmentBroadcasts.broadcast(Attachment.new(id: 4, name: "cover", record: post), channel: channel)
        end

        assert_empty reported
        assert_empty channel.sent
      end

      def test_a_failing_render_is_reported_with_the_attachment_and_the_error
        Post.broadcasts_attachment_updates_for :photos
        AttachmentBroadcasts.renderer = ->(*) { raise ArgumentError, "no route" }
        reported = errors_reported do
          AttachmentBroadcasts.broadcast(Attachment.new(id: 7, name: "photos", record: Post.new), channel: Channel.new)
        end

        assert_equal 1, reported.size
        assert_match(/Attachment#7 failed - ArgumentError: no route\z/, reported.first)
      end

      def test_a_failing_render_is_not_raised_where_rails_has_no_logger_either
        Post.broadcasts_attachment_updates_for :photos
        AttachmentBroadcasts.renderer = ->(*) { raise ArgumentError, "no route" }
        previous = Rails.logger
        Rails.logger = nil

        assert_nil AttachmentBroadcasts.broadcast(Attachment.new(id: 7, name: "photos", record: Post.new),
                                                  channel: Channel.new)
      ensure
        Rails.logger = previous
      end

      def test_a_blob_with_no_attachments_to_ask_broadcasts_nothing
        assert_nil AttachmentBroadcasts.broadcast_blob(Object.new, channel: Channel.new)
      end

      # -- the renderer, the channel and the controller it starts with ---------------------

      def test_the_renderer_it_starts_with_draws_the_chip_under_its_dom_id
        AttachmentBroadcasts.reset!
        blob = Struct.new(:id, :filename, :content_type, :byte_size).new(7, "deck.pdf", "application/pdf", 2048)
        html = AttachmentBroadcasts.renderer.call(Attachment.new(id: 3, name: "photos", blob: blob), nil)

        assert_includes html, 'id="poetry_attachment_3"'
        assert_includes html, 'data-slot="attachment"'
      end

      # The dummy host loads no turbo-rails, so a stand-in carries the channel.
      def test_the_channel_is_turbos_where_turbo_is_loaded_and_none_where_it_is_not
        defined_here = !defined?(::Turbo)

        assert_nil AttachmentBroadcasts.channel if defined_here
        Object.const_set(:Turbo, Module.new).const_set(:StreamsChannel, Class.new) if defined_here

        assert_same ::Turbo::StreamsChannel, AttachmentBroadcasts.channel
      ensure
        Object.send(:remove_const, :Turbo) if defined_here
      end

      def test_a_constant_of_the_same_name_elsewhere_is_not_taken_for_the_controller
        defined_here = !defined?(::Renderer)
        Object.const_set(:Renderer, Module.new) if defined_here
        AttachmentBroadcasts.send(:remove_const, :Renderer) if AttachmentBroadcasts.const_defined?(:Renderer, false)

        assert_operator AttachmentBroadcasts.rendering_controller, :<, ActionController::Base
      ensure
        Object.send(:remove_const, :Renderer) if defined_here
      end

      # -- the hooks on Active Storage's models ---------------------------------------------

      # The dummy host loads no Active Storage, so three stand-ins take the
      # load hooks and keep the commit callbacks they are given.
      def test_the_hooks_replace_a_chip_when_it_is_created_analyzed_and_given_a_variant
        Post.broadcasts_attachment_updates_for :photos
        attachments, blobs, variants = Array.new(3) { model }
        ActiveSupport.run_load_hooks(:active_storage_attachment, attachments)
        ActiveSupport.run_load_hooks(:active_storage_blob, blobs)
        ActiveSupport.run_load_hooks(:active_storage_variant_record, variants)

        assert_equal([[:create], [:update], [:create]],
                     [attachments, blobs, variants].map { |stand_in| stand_in.hooks.map(&:first).uniq })
        assert_equal %w[poetry_attachment_1 poetry_attachment_2 poetry_attachment_2],
                     targets_of(attachments.hooks.last.last, blobs.hooks.last.last, variants.hooks.last.last)
      end

      def test_a_blobs_hook_waits_for_its_metadata_to_change
        Post.broadcasts_attachment_updates_for :photos
        blobs = model
        ActiveSupport.run_load_hooks(:active_storage_blob, blobs)
        condition = blobs.hooks.last[1].fetch(:if)
        saved = Struct.new(:changed) { def saved_change_to_metadata? = changed }

        assert_equal [true, false],
                     [saved.new(true).instance_exec(&condition), saved.new(false).instance_exec(&condition)]
      end

      private

      # What Rails' logger is told went wrong during the block.
      def errors_reported
        sink = []
        logger = ActiveSupport::Logger.new(File::NULL)
        logger.define_singleton_method(:error) { |message = nil| sink << message }
        previous = Rails.logger
        Rails.logger = logger
        yield
        sink
      ensure
        Rails.logger = previous
      end

      # A stand-in for one of Active Storage's models.
      def model
        Class.new do
          def self.hooks = (@hooks ||= [])
          def self.after_create_commit(**options, &block) = hooks << [:create, options, block]
          def self.after_update_commit(**options, &block) = hooks << [:update, options, block]
        end
      end

      # The targets replaced when the three hooks run: on an attachment, on
      # a blob, and on a variant record of that blob.
      def targets_of(created, analyzed, varied)
        channel = Channel.new
        post = Post.new
        blob = Blob.new(attachments: [Attachment.new(id: 2, name: "photos", record: post)])
        through(channel) do
          Attachment.new(id: 1, name: "photos", record: post).instance_exec(&created)
          blob.instance_exec(&analyzed)
          Struct.new(:blob).new(blob).instance_exec(&varied)
        end
        channel.sent.map { |entry| entry[1] }
      end

      # Broadcasts go through that channel for the block.
      def through(channel)
        original = AttachmentBroadcasts.method(:channel)
        AttachmentBroadcasts.define_singleton_method(:channel) { channel }
        yield
      ensure
        AttachmentBroadcasts.define_singleton_method(:channel, original)
      end
    end
  end
end
