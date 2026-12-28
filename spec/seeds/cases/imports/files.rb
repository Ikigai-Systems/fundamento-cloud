# Opt-in: the two files of the upload in progress. Depends on `core` and `cases/imports/sessions`.

import_files.create :is_file_pending, id: "isfile001", import_session: import_sessions.is_session_uploading, relative_path: "Notes/hello.md", file_type: :document, format: "markdown", status: :pending, checksum: "abc123", file_size: 1024
import_files.create :is_file_uploaded, id: "isfile002", import_session: import_sessions.is_session_uploading, relative_path: "assets/image.png", file_type: :attachment, format: "image", status: :uploaded, checksum: "def456", file_size: 204_800, uploaded_at: 10.minutes.ago
