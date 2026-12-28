# Opt-in: reactions are polymorphic over Document, Table and ObjectComment, and object_id is a plain
# string with no foreign key, so nothing in the schema shows that one of these holds a comment's
# primary key. That was the trap in the stable-identity migration; this keeps a round trip honest.
# Depends on `core` and `cases/documents/with_comment`.

object_reactions.create :on_a_comment, id: 9201, organization: organizations.is, organization_membership: organization_memberships.om_is_pawel, object: object_comments.one, emoji: "🎉", created_at: 30.minutes.ago
object_reactions.create :on_a_document, id: 9202, organization: organizations.is, organization_membership: organization_memberships.om_is_pawel, object: documents.draft, emoji: "👍", created_at: 30.minutes.ago
