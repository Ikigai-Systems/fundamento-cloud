# What the v2 API says about a file of an import session.
class ImportFileBlueprint < Blueprinter::Base
  identifier :id

  fields :relative_path, :file_type, :format, :status, :checksum, :file_size, :error_message, :uploaded_at, :processed_at, :document_id
end
