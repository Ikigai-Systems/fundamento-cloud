# Opt-in: a stored file with a thumbnail variant, attached to `attachments.one`. Depends on `core`
# and `cases/attachments/on_documents`.
#
# Rails-owned, integer primary keys, and the blob is matched on `key`, which a tenant archive
# carries verbatim. Blob *ids* are reassigned on restore, which is why Tenant::IdMap::REMAPPED still
# names the columns pointing at them. The attachments' unique index is (record_type, record_id, name,
# blob_id), the one declared unique key whose columns a restore does not all preserve; that is why the
# round trip asserts that restoring twice is a no-op.

blob = ActiveStorage::Blob.create!(id: 9402, key: "document-file-key", filename: "notes.txt", content_type: "text/plain", service_name: "test", byte_size: 64, checksum: "aGVsbG8gZG9jdW1lbnQgZmlsZQ==", metadata: { identified: true })
ActiveStorage::Attachment.create!(id: 9412, name: "file", record: attachments.one, blob: blob, created_at: 1.hour.ago)
ActiveStorage::VariantRecord.create!(id: 9421, blob: blob, variation_digest: "thumbnail-digest")
