class SpaceBlueprint < Blueprinter::Base
  identifier :id

  fields :name, :archived, :access_mode, :created_at, :updated_at

  # What the React pages and the editor get. Keep app/javascript/types.ts in sync.
  view :react do
    field(:icon) { |space| space.icon&.as_json }
    field :hierarchy
  end

  # v1 keeps the npi duplicate of the id so existing clients don't break.
  view :with_documents do
    field :documents do |space|
      SpaceBlueprint.serialize_hierarchy(space, npi: true)
    end
  end

  # The v2 API: the tree is opt-in (see Api::V2::SpacesController) and has no npi.
  view :v2_with_documents do
    field :documents do |space|
      SpaceBlueprint.serialize_hierarchy(space, npi: false)
    end
  end

  view :mcp do
    field :documents do |space|
      SpaceBlueprint.serialize_hierarchy(space, npi: false)
    end
  end

  def self.serialize_hierarchy(space, npi: false)
    # Only id, title, icon and color are serialised below; skip the sync blob and the
    # has_versions subquery entirely.
    documents_by_id = space
      .documents_from_hierarchy(scope: space.documents.select(:id, :title, *HasIcon::COLUMNS, *HasColor::COLUMNS))
      .index_by(&:id)
    serialize_hierarchy_nodes(space.hierarchy, documents_by_id, npi:)
  end

  def self.serialize_hierarchy_nodes(nodes, documents_by_id, npi: false)
    Array(nodes).flat_map do |node|
      document = documents_by_id[node["id"]]
      children = node["children"] || []

      # Orphaned hierarchy entry: promote its children, matching SpaceSidebarTree#build.
      # Previously documents_from_hierarchy spliced these out in memory before we got
      # here, so an unhandled nil raised NoMethodError.
      next serialize_hierarchy_nodes(children, documents_by_id, npi:) if document.nil?

      node = {
        id: document.id,
        title: document.title,
        icon: document.icon&.as_json,
        color: document.color,
        children: serialize_hierarchy_nodes(children, documents_by_id, npi:),
      }
      node[:npi] = document.id if npi # Only v1 sends it, for existing clients; the editor, MCP and v2 don't use it

      [node]
    end
  end
end
