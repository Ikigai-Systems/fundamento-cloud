class TableBlueprint < Blueprinter::Base
  identifier :id

  fields :name, :color, :space_id, :archived, :created_at, :updated_at

  field(:icon) { |table| table.icon&.as_json }

  # The v2 API: the table and its column schema (not its rows; those are paged separately).
  # A select column without options of its own offers the values its rows use, so pass those
  # rows as `rows`.
  view :v2 do
    field :columns do |table, options|
      table.columns_in_order.map { |column| TableDataBlueprint.serialize_column(column, options[:rows] || []) }
    end
  end

  # What the React pages and the editor get: also the name as it is typed into the editor (see
  # HasIcon). Keep app/javascript/types.ts in sync.
  view :react do
    fields :title_for_editing, :organization_id
  end
end
