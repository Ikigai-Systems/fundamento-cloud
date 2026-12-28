# Opt-in: the cell values of `projects` (three rows) and `orders` (one row). Depends on `core`,
# `cases/tables/empty`, `cases/tables/columns` and `cases/tables/rows`.

without_table_change_events do
  project_rows = { jira: :projects_row_1, confluence: :projects_row_2, monday: :projects_row_3 }

  tables_cells.defaults organization: organizations.is

  {
    jira: { project_key: "JIRA", project_name: "Jira", project_description: "Some project tracking tool", project_value: "3*5" },
    confluence: { project_key: "CONFLUENCE", project_name: "Confluence", project_description: "Some knowledge sharing tool", project_value: "5 - 2" },
    monday: { project_key: "MON", project_name: "Monday", project_description: "Hardest day of the week", project_value: "0-1" }
  }.each do |name, values|
    values.each do |column, value|
      tables_cells.create :"projects_#{name}_#{column.to_s.delete_prefix("project_")}", table: tables.projects, column: tables_columns.public_send(column), row: tables_rows.public_send(project_rows.fetch(name)), value: value
    end
  end

  tables_cells.create :orders_hawaii_pizza, table: tables.orders, column: tables_columns.orders_pizza, row: tables_rows.orders_row_1, value: "Hawaii"
  tables_cells.create :orders_hawaii_pizza_who, table: tables.orders, column: tables_columns.orders_who, row: tables_rows.orders_row_1, value: "user_stefan"
end
