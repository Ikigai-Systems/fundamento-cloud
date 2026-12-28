# Opt-in: an attachment hanging off each shared document. Depends on `core`.

attachments.create :one, id: "one", organization: organizations.is, filename: "MyString", mime_type: "MyString", parent: documents.published
attachments.create :two, id: "two", organization: organizations.is, filename: "MyString", mime_type: "MyString", parent: documents.draft
