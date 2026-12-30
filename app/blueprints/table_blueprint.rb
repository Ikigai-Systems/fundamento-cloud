class TableBlueprint < Blueprinter::Base
  identifier :id

  fields :name, :color, :space_id, :archived, :created_at, :updated_at

  field(:icon) { |table| table.icon&.as_json }

  # What the React pages and the editor get: also the name as it is typed into the editor (see
  # HasIcon). Keep app/javascript/types.ts in sync.
  view :react do
    fields :title_for_editing, :organization_id
  end
end
