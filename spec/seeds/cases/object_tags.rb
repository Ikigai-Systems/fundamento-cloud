# Opt-in: document one tagged status/wip and project/tomorrow. Depends on `core` and `cases/tags`.

object_tags.create :one_status_wip, organization: organizations.is, tag: tags.is_status_wip, object: documents.one
object_tags.create :one_project_tomorrow, organization: organizations.is, tag: tags.is_project_tomorrow, object: documents.one
