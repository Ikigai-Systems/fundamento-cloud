# Opt-in: four tables in the default "is" space. Depends on `core`. Columns, rows and cells are
# separate cases (`table_columns`, `table_rows`, `table_cells`), each needing this one.

without_table_change_events do
  tables.defaults organization: organizations.is, space: spaces.is_default

  tables.create_seed :users, id: "users", name: "Users"
  tables.create_seed :users_tracker, id: "users_tracker", name: "Users Tracker"
  tables.create_seed :projects, id: "projects", name: "Projects"
  tables.create_seed :orders, id: "orders", name: "Orders"
end
