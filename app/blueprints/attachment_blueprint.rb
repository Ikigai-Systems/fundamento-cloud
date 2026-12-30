class AttachmentBlueprint < Blueprinter::Base
  identifier :id

  field(:name) { |attachment| attachment.filename.presence || attachment.file.try(:filename).to_s }
  field(:mime_type) { |attachment| attachment.media_type }
  field(:size) { |attachment| attachment.byte_size }
  field(:parent) { |attachment| {type: attachment.parent_type.underscore, id: attachment.parent_id} }

  # What to paste into a document to show the attachment there.
  field(:embed) { |attachment| attachment.embed_markdown }

  field :created_at
end
