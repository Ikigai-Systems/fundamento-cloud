# What the v2 API says about an import session. The counts are computed from its files.
class ImportSessionBlueprint < Blueprinter::Base
  identifier :id

  fields :status, :source_format, :total_files, :uploaded_files, :processed_files, :failed_files, :skipped_files,
    :expires_at, :started_processing_at, :completed_processing_at, :created_at
end
