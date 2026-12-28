Oaken.lookup_paths.replace(["spec/seeds"])
Oaken.loader.seed "core"

# The app adds a document to its space's hierarchy in a service, not a model callback, so the
# seeded documents are not in the sidebar yet, so build the hierarchy here.
Space.find_each do |space|
  hierarchy = Document.where(space_id: space.id).order(:created_at).map { |d| space.create_hierarchy_node(d.id) }
  space.update_column(:hierarchy, hierarchy) if hierarchy.any?
end
