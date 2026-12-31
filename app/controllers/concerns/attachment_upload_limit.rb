# Refuses an attachment over Limits::ATTACHMENT_UPLOAD_BYTES, for the controllers that take
# one. The including controller says how it answers, by defining #upload_too_large!.
#
# The headers say how big the body is before any of it is read, so an upload that is plainly
# too large is refused without receiving it. A body with no length (chunked) is caught on the
# file itself once it has been received.
module AttachmentUploadLimit
  extend ActiveSupport::Concern

  # What a multipart body adds to the file: its boundaries and the other fields.
  MULTIPART_OVERHEAD = 1.megabyte

  included do
    before_action :refuse_oversized_upload, only: :create
  end

  private

  def refuse_oversized_upload
    limit = Limits::ATTACHMENT_UPLOAD_BYTES
    return upload_too_large!(limit) if request.content_length.to_i > limit + MULTIPART_OVERHEAD

    file = params[:file]
    upload_too_large!(limit) if file.respond_to?(:size) && file.size > limit
  end
end
