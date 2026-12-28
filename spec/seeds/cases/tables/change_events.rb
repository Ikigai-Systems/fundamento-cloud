# Opt-in: a table's change log. Depends on `core` and `cases/tables/empty`. Integer primary key, matched on
# the (table_id, sequential_id) counter, so a round trip proves that counter survives an archive,
# which is the whole reason it exists.

tables_change_events.defaults organization: organizations.is

tables_change_events.create :projects_first_edit, id: 9001, table: tables.projects, actor_id: users.pawel.id, kind: 0, source: "ui", sequential_id: 1, payload: { "row_id" => "projects_row_one", "column_id" => "projects_jira", "before" => "JIRA", "after" => "LINEAR" }, created_at: 2.hours.ago
tables_change_events.create :projects_second_edit, id: 9002, table: tables.projects, actor_id: users.pawel.id, kind: 1, source: "ui", sequential_id: 2, payload: { "row_id" => "projects_row_two" }, created_at: 1.hour.ago
# A second table, to prove the counter is per-table rather than global.
tables_change_events.create :orders_first_edit, id: 9003, table: tables.orders, kind: 0, source: "system", sequential_id: 1, payload: {}, created_at: 1.hour.ago
