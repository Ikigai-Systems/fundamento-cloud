module Api
  module V2
    # Files attached to documents. A document's content points at one as `![name](attachment:<id>)`
    # (see Attachment#embed_markdown); this is how a client looks at it, downloads it, or adds one.
    #
    # Whoever may see the document an attachment belongs to may see the attachment, and whoever
    # may change the document may add to it.
    class AttachmentsController < BaseController
      include AttachmentUploadLimit

      idempotent :create

      def show
        attachment = find_attachment
        return unless stale_for?(attachment.id, attachment.updated_at, attachment.filename, attachment.byte_size)

        render json: AttachmentBlueprint.render_as_hash(attachment)
      end

      # The bytes. A file in Active Storage is a redirect to a short-lived signed URL, so it is
      # never cached; one stored in the database is served from here, validated by its checksum.
      # Always as a download: the type is only what the uploader claimed.
      def content
        attachment = find_attachment

        if attachment.file.attached?
          response.headers["Cache-Control"] = "no-store"
          redirect_to attachment.download_url(disposition: "attachment"), allow_other_host: true
        elsif stale?(strong_etag: attachment.checksum)
          expires_in 1.hour
          send_data attachment.data.to_s, type: attachment.media_type, filename: attachment.filename.presence || attachment.id, disposition: "attachment"
        end
      end

      def create
        attrs = body_params(:document_id, :file)
        document = current_organization.documents.find(attrs.require(:document_id))
        authorize_visible!(document)
        raise ActionController::ParameterMissing, :file unless attrs[:file].respond_to?(:original_filename)

        attachment = current_organization.attachments.new(parent: document, filename: attrs[:file].original_filename, mime_type: attrs[:file].content_type)
        attachment.file.attach(io: attrs[:file], filename: attrs[:file].original_filename, content_type: attrs[:file].content_type)
        authorize attachment, :create?
        attachment.save!

        response.headers["Location"] = api_v2_attachment_url(attachment)
        render json: AttachmentBlueprint.render_as_hash(attachment), status: :created
      end

      private

      def upload_too_large!(max_bytes)
        raise Problems::PayloadTooLarge.new(max_bytes)
      end

      def find_attachment
        attachment = Attachment.resolve!(params[:id], scope: current_organization.attachments)
        authorize_visible!(attachment)
        attachment
      end
    end
  end
end
