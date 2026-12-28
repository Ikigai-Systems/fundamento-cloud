# Opt-in: three rows in `projects` and one in `orders`. Depends on `core` and `cases/tables/empty`.

without_table_change_events do
  tables_rows.defaults organization: organizations.is

  tables_rows.create :projects_row_1, id: "projects_row_1", table: tables.projects
  tables_rows.create :projects_row_2, id: "projects_row_2", table: tables.projects, previous_row: tables_rows.projects_row_1
  tables_rows.create :projects_row_3, id: "projects_row_3", table: tables.projects, previous_row: tables_rows.projects_row_2
  tables_rows.create :orders_row_1, id: "orders_row_1", table: tables.orders
end
