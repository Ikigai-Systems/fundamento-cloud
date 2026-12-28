# Opt-in: the `orders` table tagged status/wip and project/tomorrow. Depends on `core`, `cases/tables/empty`
# and `cases/tags/catalog`.

object_tags.create :orders_status_wip, organization: organizations.is, tag: tags.is_status_wip, object: tables.orders
object_tags.create :orders_project_tomorrow, organization: organizations.is, tag: tags.is_project_tomorrow, object: tables.orders
