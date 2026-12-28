# Opt-in: document one tagged status/wip and project/tomorrow. Depends on `core` and `cases/tags/catalog`.

object_tags.create :draft_status_wip, organization: organizations.is, tag: tags.is_status_wip, object: documents.draft
object_tags.create :draft_project_tomorrow, organization: organizations.is, tag: tags.is_project_tomorrow, object: documents.draft
