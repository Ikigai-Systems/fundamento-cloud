# Opt-in: the columns of the `projects`, `orders` and `users_tracker` tables. Depends on `core` and
# `cases/tables/empty`.

without_table_change_events do
  tables_columns.defaults organization: organizations.is

  tables_columns.create :project_key, id: "project_key", name: "Key", table: tables.projects, kind: :string
  tables_columns.create :project_name, id: "project_name", name: "Name", table: tables.projects, kind: :string, previous_column: tables_columns.project_key
  tables_columns.create :project_description, id: "project_description", name: "Description", table: tables.projects, kind: :string, previous_column: tables_columns.project_name
  tables_columns.create :project_value, id: "project_value", name: "Value", table: tables.projects, kind: :string, previous_column: tables_columns.project_description

  tables_columns.create :orders_pizza, id: "orders_pizza", name: "Pizza", table: tables.orders, kind: :string
  tables_columns.create :orders_who, id: "orders_who", name: "Who", table: tables.orders, kind: :string, previous_column: tables_columns.orders_pizza

  tables_columns.create :users_tracker_count, id: "users_tracker_count", name: "Users Count", table: tables.users_tracker, kind: :number
  tables_columns.create :users_tracker_counted_at, id: "users_tracker_counted_at", name: "Counted At", table: tables.users_tracker, kind: :string, previous_column: tables_columns.users_tracker_count
end
