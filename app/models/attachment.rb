class Attachment < ApplicationRecord
  include NpiOrdering

  belongs_to :organization
  belongs_to :parent, polymorphic: true

  # Active Storage association for migrating from database storage
  has_one_attached :file

  # True while the stable-identity rewrite is part-way through: npi holds what will become the
  # primary key, and `id` is still the integer.
  def self.in_transition? = column_names.include?("npi")

  # Resolves an attachment by whichever identifier the document happens to hold.
  #
  # Content and ids cannot flip in one step. The rewrite commits as it goes so that an
  # interruption can be resumed rather than redone, which means that for its duration one
  # document may reference the integer id it was written with and the next may reference the
  # npi. Both have to resolve, or half the documents show broken attachments until the rewrite
  # finishes.
  #
  # Collapses back to a plain lookup once npi has been dropped.
  def self.resolve!(param, scope: all)
    return scope.find(param) unless in_transition?

    scope.where(id: param).or(scope.where(npi: param)).first ||
      raise(ActiveRecord::RecordNotFound, "Couldn't find Attachment with id or npi #{param.inspect}")
  end


  # Several at once, by whichever identifier a document holds (see resolve!). Without the file
  # data, which is a whole file per row for the attachments that predate Active Storage.
  def self.resolve_many(params, scope: all)
    scope = scope.select(*column_names.excluding("data"))
    return scope.where(id: params) unless in_transition?

    scope.where(id: params).or(scope.where(npi: params))
  end

  # Where to send a browser for this attachment's file, named after the attachment rather than
  # its blob. One blob can back several attachments: an import shares its upload's blob with the
  # Attachment it creates, and a blob reused by content keeps the name it was first uploaded
  # under, so naming the download after the blob could show one member another's filename.
  #
  # Active Storage still forces `attachment` disposition for types unsafe to render inline.
  def download_url(disposition: "inline")
    file.blob.url(disposition: disposition, filename: filename.presence || file.filename)
  end

  def media_type
    mime_type.presence || file.try(:content_type).presence || "application/octet-stream"
  end

  # Known without downloading the file when it is in Active Storage.
  def byte_size
    file.attached? ? file.blob.byte_size : data.to_s.bytesize
  end

  # What identifies the bytes, for a cache to validate them by.
  def checksum
    file.attached? ? file.blob.checksum : Digest::MD5.base64digest(data.to_s)
  end

  # How a document points at this attachment: an image, a file, a video or an audio block,
  # chosen by the extension when the Markdown is read back. A bracket in the name is escaped.
  def embed_markdown
    "![#{filename.to_s.gsub(/([\\\[\]])/, '\\\\\1')}](attachment:#{id}#{File.extname(filename.to_s).downcase})"
  end

  # Helper method to check which storage is being used
  def stored_in_active_storage?
    file.attached?
  end

  def stored_in_database?
    data.present?
  end
end
