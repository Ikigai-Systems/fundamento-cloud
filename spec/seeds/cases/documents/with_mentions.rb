# Opt-in: mentions between documents and users, current and stale. Depends on `core` and `cases/documents/with_version`.

ikigai = organizations.is
version = versions.published_version_1

object_references.create :doc_mention_to_doc, source_node_id: "550e8400-e29b-41d4-a716-446655440001", source: documents.draft, target_type: "Document", target_id: documents.published.id, title: "Two", current: true, organization: ikigai
object_references.create :doc_mention_to_user, source_node_id: "550e8400-e29b-41d4-a716-446655440003", source: documents.draft, target_type: "User", target_id: users.stefan.id, title: "Stefan Piotrowski", current: true, organization: ikigai
# A mention of a document that no longer exists.
object_references.create :broken_doc_mention, source_node_id: "550e8400-e29b-41d4-a716-446655440004", source: documents.published, target_type: "Document", target_id: nil, title: "Deleted Document", current: true, organization: ikigai
object_references.create :old_version_mention, source_node_id: "550e8400-e29b-41d4-a716-446655440005", source: documents.published, target_type: "Document", target_id: documents.draft.id, title: "One", current: false, organization: ikigai
object_references.create :doc_mention_with_version, source_node_id: "550e8400-e29b-41d4-a716-446655440010", source: documents.draft, target_type: "User", target_id: users.stefan.id, title: "Stefan Piotrowski", current: true, organization: ikigai, source_version_id: version.id, created_at: 3.days.ago
object_references.create :non_current_user_mention, source_node_id: "550e8400-e29b-41d4-a716-446655440011", source: documents.published, target_type: "User", target_id: users.stefan.id, title: "Stefan Piotrowski", current: false, organization: ikigai, source_version_id: version.id, created_at: 5.days.ago
