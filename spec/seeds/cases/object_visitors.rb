# Opt-in: who last opened which object, one of each object type. Depends on `core` and `cases/tables`.
#
# No organization_id: the export reaches these through the document or table they record a visit
# to (TableRegistry::POLYMORPHIC). Integer primary key, matched on (object_id, object_type, user_id).

object_visitors.create :pawel_visited_draft_document, object: documents.draft, user: users.pawel, visited_at: 2.days.ago
object_visitors.create :stefan_visited_projects_table, object: tables.projects, user: users.stefan, visited_at: 1.day.ago
