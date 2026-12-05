# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    # The lifecycle over duck-typed stand-ins for Active Storage's blob,
    # attachment and representation: the dummy host loads no Active
    # Storage, and the lifecycle reads only its public surface.
    class AttachmentLifecycleTest < ActiveSupport::TestCase
      Representation = Struct.new(:processed, keyword_init: true) do
        def processed? = processed
      end
      LazyRepresentation = Struct.new(:name)

      Blob = Struct.new(:id, :filename, :content_type, :byte_size, :analyzed, :metadata, :representable, :rep,
                        keyword_init: true) do
        def analyzed? = analyzed
        def image? = content_type.to_s.start_with?("image/")
        def representable? = representable
        def representation(_variant) = rep
      end

      Attachment = Struct.new(:id, :blob, :name, :record, keyword_init: true) do
        def representation(variant) = blob.representation(variant)
      end

      AttachedOne = Struct.new(:attachment, keyword_init: true) do
        def attached? = !attachment.nil?
      end

      View = Struct.new(:blob_path, keyword_init: true) do
        def t(key) = "t:#{key}"
        def number_to_human_size(bytes) = "#{bytes / 1024} KB"
        def rails_blob_path(_blob, disposition:) = "#{blob_path}?disposition=#{disposition}"
      end

      def image_blob(**overrides)
        Blob.new(id: 7, filename: "photo.png", content_type: "image/png", byte_size: 2048, analyzed: true,
                 metadata: { "width" => 10, "height" => 10 }, representable: true,
                 rep: Representation.new(processed: true), **overrides)
      end

      def test_resolves_an_attached_one_an_attachment_and_a_bare_blob
        blob = image_blob
        attachment = Attachment.new(id: 3, blob: blob, name: :cover)

        assert_equal blob, AttachmentLifecycle.new(AttachedOne.new(attachment: attachment)).blob
        assert_equal attachment, AttachmentLifecycle.new(attachment).attachment
        assert_equal blob, AttachmentLifecycle.new(blob).blob
        assert_nil AttachmentLifecycle.new(blob).attachment
        refute_predicate AttachmentLifecycle.new(AttachedOne.new(attachment: nil)), :present?
        refute_predicate AttachmentLifecycle.new(nil), :present?
      end

      def test_done_with_a_processed_representation
        lifecycle = AttachmentLifecycle.new(image_blob, variant: :thumb)

        assert_equal :done, lifecycle.state
        assert_predicate lifecycle, :image_ready?
        assert_equal "2 KB · PNG", lifecycle.description(View.new)
      end

      def test_processing_until_analyzed_and_until_the_variant_is_processed
        pending = AttachmentLifecycle.new(image_blob(analyzed: false, metadata: {}), variant: :thumb)

        assert_equal :processing, pending.state
        refute_predicate pending, :image_ready?

        unprocessed = AttachmentLifecycle.new(image_blob(rep: Representation.new(processed: false)),
                                              variant: :thumb)

        assert_equal :processing, unprocessed.state
        refute_predicate unprocessed, :image_ready?
      end

      def test_a_lazily_processed_representation_is_never_pending
        lifecycle = AttachmentLifecycle.new(image_blob(rep: LazyRepresentation.new("thumb")),
                                            variant: :thumb)

        assert_equal :done, lifecycle.state
        assert_predicate lifecycle, :image_ready?
      end

      def test_an_image_analyzed_without_dimensions_is_the_error_state
        lifecycle = AttachmentLifecycle.new(image_blob(metadata: { "identified" => true }), variant: :thumb)

        assert_equal :error, lifecycle.state
        refute_predicate lifecycle, :image_ready?
        assert_equal "t:poetry.attachment.unprocessable", lifecycle.description(View.new)
      end

      # Active Storage's analyzer list decides whether missing dimensions
      # mean a failure: an app with no analyzer that takes images never
      # writes them. The dummy host loads no Active Storage, so a stand-in
      # module carries the list for the test.
      def test_missing_dimensions_are_an_error_only_when_an_analyzer_takes_images
        blob = image_blob(metadata: { "identified" => true })
        analyzer = Class.new do
          def self.accept?(_blob) = true
        end
        none = Class.new do
          def self.accept?(_blob) = false
        end

        with_active_storage_analyzers([none]) do
          assert_equal :done, AttachmentLifecycle.new(blob, variant: :thumb).state,
                       "no image analyzer: the image is fine"
        end
        with_active_storage_analyzers([none, analyzer]) do
          assert_equal :error, AttachmentLifecycle.new(blob, variant: :thumb).state
        end
      end

      def with_active_storage_analyzers(analyzers)
        defined_here = !defined?(::ActiveStorage)
        Object.const_set(:ActiveStorage, Module.new) if defined_here
        ::ActiveStorage.define_singleton_method(:analyzers) { analyzers }
        yield
      ensure
        ::ActiveStorage.singleton_class.remove_method(:analyzers)
        Object.send(:remove_const, :ActiveStorage) if defined_here
      end

      def test_without_a_variant_an_image_is_done_with_its_icon
        lifecycle = AttachmentLifecycle.new(image_blob)

        assert_equal :done, lifecycle.state
        refute_predicate lifecycle, :image_ready?
        assert_equal :image, lifecycle.icon
      end

      def test_icons_follow_the_content_type_family
        icon = ->(type, name = "f.bin") { AttachmentLifecycle.new(image_blob(content_type: type, filename: name)).icon }

        assert_equal :film, icon.call("video/mp4")
        assert_equal :music, icon.call("audio/mpeg")
        assert_equal :"file-archive", icon.call("application/zip")
        assert_equal :"file-text", icon.call("application/pdf")
        assert_equal :"file-text", icon.call("text/csv")
        assert_equal :file, icon.call("application/octet-stream")
      end

      def test_a_non_image_is_done_whatever_its_metadata
        lifecycle = AttachmentLifecycle.new(image_blob(content_type: "application/pdf", filename: "deck.pdf",
                                                       metadata: {}))

        assert_equal :done, lifecycle.state
        assert_equal "2 KB · PDF", lifecycle.description(View.new)
      end

      def test_dom_id_and_download_path
        attachment = Attachment.new(id: 3, blob: image_blob, name: :cover)

        assert_equal "poetry_attachment_3", AttachmentLifecycle.new(attachment).dom_id
        assert_equal "poetry_blob_7", AttachmentLifecycle.new(image_blob).dom_id
        assert_equal "/blobs/x?disposition=attachment",
                     AttachmentLifecycle.new(attachment).download_path(View.new(blob_path: "/blobs/x"))
        assert_nil AttachmentLifecycle.new(attachment).download_path(Object.new)
      end

      # -- what the view holds answers less than Active Storage's blob -------------

      # A blob that answers its filename and nothing else.
      BareBlob = Struct.new(:filename, keyword_init: true)
      # A blob that answers its content type too, and no question about itself.
      TypedBlob = Struct.new(:filename, :content_type, keyword_init: true)

      def test_a_blob_that_answers_only_its_filename_is_a_finished_file
        lifecycle = AttachmentLifecycle.new(BareBlob.new(filename: "README"))

        assert_predicate lifecycle, :present?
        assert_equal ["", :file, :done, nil, ""],
                     [lifecycle.content_type, lifecycle.icon, lifecycle.state, lifecycle.dom_id,
                      lifecycle.description(View.new)]
        assert_equal [false, false, false, false],
                     [lifecycle.image?, lifecycle.unprocessable?, lifecycle.representable?,
                      lifecycle.pending_representation?]
      end

      def test_a_blob_with_no_answer_about_images_is_one_by_its_content_type
        image = AttachmentLifecycle.new(TypedBlob.new(filename: "a.png", content_type: "image/png"), variant: :thumb)
        text = AttachmentLifecycle.new(TypedBlob.new(filename: "a.txt", content_type: "text/plain"), variant: :thumb)

        assert_equal [true, :image, true], [image.image?, image.icon, image.representable?]
        assert_equal [false, :"file-text", false], [text.image?, text.icon, text.representable?]
      end

      def test_an_image_with_no_metadata_to_read_is_done
        assert_equal :done, AttachmentLifecycle.new(TypedBlob.new(filename: "a.png", content_type: "image/png")).state
      end

      def test_the_blobs_own_answers_win_over_its_content_type
        not_an_image = Class.new(Blob) { def image? = false }
        unreadable = AttachmentLifecycle.new(not_an_image.new(filename: "raw.png", content_type: "image/png"))
        flat = AttachmentLifecycle.new(image_blob(representable: false), variant: :thumb)

        assert_equal [false, :file], [unreadable.image?, unreadable.icon]
        assert_equal [false, :done], [flat.representable?, flat.state]
      end

      # -- the edges of each answer ------------------------------------------------

      def test_dimensions_are_read_under_either_kind_of_key_and_no_metadata_holds_none
        symbols = AttachmentLifecycle.new(image_blob(metadata: { width: 10 }), variant: :thumb)
        none = AttachmentLifecycle.new(image_blob(metadata: nil), variant: :thumb)

        assert_equal %i[done error], [symbols.state, none.state]
      end

      # A constant of that name with no analyzer list is not Active Storage:
      # missing dimensions are then an error, as with no Active Storage at all.
      def test_a_namespace_with_no_analyzer_list_is_read_as_no_active_storage
        defined_here = !defined?(::ActiveStorage)
        Object.const_set(:ActiveStorage, Module.new) if defined_here

        assert_equal :error, AttachmentLifecycle.new(image_blob(metadata: {}), variant: :thumb).state if defined_here
      ensure
        Object.send(:remove_const, :ActiveStorage) if defined_here
      end

      def test_the_attachments_own_representation_is_asked_before_the_blobs
        own = Struct.new(:id, :blob, :rep, keyword_init: true) do
          def representation(_variant) = rep
        end
        attachment = own.new(id: 3, blob: image_blob, rep: Representation.new(processed: false))

        assert_equal :processing, AttachmentLifecycle.new(attachment, variant: :thumb).state
      end

      def test_a_representation_nobody_asked_for_holds_nothing_back
        lifecycle = AttachmentLifecycle.new(image_blob(rep: Representation.new(processed: false)))

        assert_equal [:done, false], [lifecycle.state, lifecycle.pending_representation?]
      end

      def test_the_description_leaves_out_a_size_or_an_extension_it_does_not_have
        assert_equal "2 KB", AttachmentLifecycle.new(image_blob(filename: "README")).description(View.new)
        assert_equal "PNG", AttachmentLifecycle.new(image_blob(byte_size: nil)).description(View.new)
      end

      def test_the_dom_id_is_the_attachments_then_the_blobs_then_none
        unsaved = Attachment.new(id: nil, blob: image_blob)

        assert_equal "poetry_blob_7", AttachmentLifecycle.new(unsaved).dom_id
        assert_nil AttachmentLifecycle.new(image_blob(id: nil)).dom_id
      end

      def test_only_what_answers_both_attached_and_attachment_is_unwrapped
        blob = image_blob
        many = Struct.new(:blob) { def attached? = true }.new(blob)
        holder = Struct.new(:attachment, :blob).new(:another, blob)

        assert_equal [many, holder],
                     [AttachmentLifecycle.new(many).attachment, AttachmentLifecycle.new(holder).attachment]
        assert_nil AttachmentLifecycle.new(nil).attachment
      end
    end
  end
end
