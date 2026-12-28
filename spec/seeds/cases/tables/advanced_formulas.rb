# Opt-in: `projects` with a formula column (Title) in place of the plain Value column, and its
# cells. Self-contained: use it instead of `table_columns` and `table_cells`, not with them, since
# both define the same columns. Depends on `core`, `cases/tables/empty` and `cases/tables/rows`.

without_table_change_events do
  project_rows = { jira: :projects_row_1, confluence: :projects_row_2, monday: :projects_row_3 }

  tables_columns.defaults organization: organizations.is

  tables_columns.create :project_key, id: "project_key", name: "Key", table: tables.projects, kind: :string
  tables_columns.create :project_name, id: "project_name", name: "Name", table: tables.projects, kind: :string, previous_column: tables_columns.project_key
  tables_columns.create :project_description, id: "project_description", name: "Description", table: tables.projects, kind: :string, previous_column: tables_columns.project_name
  tables_columns.create :project_title, id: "project_title", name: "Title", table: tables.projects, kind: :formula, formula: %(Concatenate(CurrentRow("Key"), " ", CurrentRow("Name"))), previous_column: tables_columns.project_description

  tables_cells.defaults organization: organizations.is

  {
    jira: { project_key: "JIRA", project_name: "Jira", project_description: "Some project tracking tool", project_title: "3*5" },
    confluence: { project_key: "CONFLUENCE", project_name: "Confluence", project_description: "Some knowledge sharing tool", project_title: "5 - 2" },
    monday: { project_key: "MON", project_name: "Monday", project_description: "Hardest day of the week", project_title: "0-1" }
  }.each do |name, values|
    values.each do |column, value|
      tables_cells.create :"projects_#{name}_#{column.to_s.delete_prefix("project_")}", table: tables.projects, column: tables_columns.public_send(column), row: tables_rows.public_send(project_rows.fetch(name)), value: value
    end
  end
end
