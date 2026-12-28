# Opt-in: one comment by Pawel on document one. Depends on `core`.

object_comments.create :one,
  id: "one",
  organization: organizations.is,
  organization_membership: organization_memberships.om_is_pawel,
  object: documents.draft,
  content: [{ type: "paragraph", content: [{ type: "text", text: "Test comment" }] }].to_json,
  created_at: 1.hour.ago,
  updated_at: 1.hour.ago
