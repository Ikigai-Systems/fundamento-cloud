Oaken.lookup_paths.replace(["spec/seeds"])
Oaken.loader.seed "core"

# The app adds a document to its space's hierarchy in a service, not a model callback, so the
# seeded documents are not in the sidebar yet. appFixtures rebuilds this too for specs that call it.
Space.find_each do |space|
  hierarchy = Document.where(space_id: space.id).order(:created_at).map { |d| space.create_hierarchy_node(d.id) }
  space.update_column(:hierarchy, hierarchy) if hierarchy.any?
end
