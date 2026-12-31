class AttachmentsController < ApplicationController
  include EnsureOrganization

  include AttachmentUploadLimit

  after_action :verify_authorized

  def show
    @attachment = Attachment.resolve!(params[:id], scope: current_organization.attachments)

    authorize @attachment, :show?

    # Dual-read: Read from Active Storage if available, fallback to database
    if @attachment.file.attached?
      redirect_to @attachment.download_url, allow_other_host: true
    else
      send_data @attachment.data, type: @attachment.mime_type, disposition: "inline"
    end
  end

  def create
    # build a photo and pass it into a block to set other attributes
    @attachment = current_organization.attachments.new(attachment_params) do |t|
      if params[:file]
        uploaded_file = params[:file]

        # Store metadata only (not file data in database)
        t.filename = uploaded_file.original_filename
        t.mime_type = uploaded_file.content_type

        # Active Storage only (no database write)
        t.file.attach(
          io: uploaded_file,
          filename: uploaded_file.original_filename,
          content_type: uploaded_file.content_type
        )
      end
    end

    authorize @attachment, :create?

    if @attachment.save
      render json: @attachment.as_json(only: [:id, :filename, :mime_type, :parent_id, :parent_type, :created_at, :updated_at]).merge({location: attachment_url(@attachment)}), status: :created
    else
      render json: @attachment.errors, status: :unprocessable_content
    end
  end

  def destroy
    @attachment = Attachment.resolve!(params[:id], scope: current_organization.attachments)

    authorize @attachment, :update?

    @attachment.destroy
  end

  protected

  # The editor shows a failed upload; the JSON says why.
  def upload_too_large!(max_bytes)
    render json: {error: "The file may be at most #{max_bytes / 1.megabyte} MB.", max_bytes: max_bytes}, status: :content_too_large
  end

  def attachment_params
    params.require(:attachment).permit(
      :parent_id,
      :parent_type,
    )
  end
end
