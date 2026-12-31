require "rails_helper"

RSpec.describe SpaceBlueprint do
  describe "view :react" do
    it "carries the icon and the hierarchy the sidebar is drawn from" do
      space = spaces.is_default
      space.update!(hierarchy: [{"id" => documents.draft.id, "children" => []}])

      result = described_class.render_as_hash(space, view: :react)

      expect(result).to include(id: space.id, name: space.name, hierarchy: space.hierarchy)
      expect(result).to have_key(:icon)
    end
  end

  describe ".render_as_hash" do
    it "returns a nested id/npi/title/icon/children shape for a two-level hierarchy" do
      documents.draft.update_columns(icon_type: Icon::EMOJI, icon_value: "🔥")
      space = spaces.is_default
      space.update!(hierarchy: [
        { "id" => documents.draft.id, "children" => [
          { "id" => documents.published.id, "children" => [] },
        ] },
      ])

      result = SpaceBlueprint.render_as_hash(space, view: :with_documents)

      expect(result[:documents]).to eq([
        {
          id: documents.draft.id,
          npi: documents.draft.id,
          title: documents.draft.title,
          icon: { type: "emoji", value: "🔥" },
          color: nil,
          children: [
            {
              id: documents.published.id,
              npi: documents.published.id,
              title: documents.published.title,
              icon: nil,
              color: nil,
              children: [],
            },
          ],
        },
      ])
    end

    # Same rule, different cause: a trashed document is one this serializer cannot see,
    # so it must drop out and its children move up, exactly as an orphan does. The
    # sidebar and the API have to agree about what is visible.
    it "promotes the children of a trashed document" do
      space = spaces.is_default
      space.update!(hierarchy: [
        { "id" => documents.draft.id, "children" => [
          { "id" => documents.published.id, "children" => [] },
        ] },
      ])
      documents.draft.trash!(by: users.pawel)

      result = SpaceBlueprint.render_as_hash(space.reload, view: :with_documents)

      expect(result[:documents].map { _1[:id] }).to eq([documents.published.id])
    end

    it "promotes the children of an orphaned hierarchy entry" do
      # Space#documents_from_hierarchy no longer splices orphans out in memory before we
      # get here, so this has to be handled at render time — as SpaceSidebarTree does.
      space = spaces.is_default
      space.update!(hierarchy: [
        { "id" => "does-not-exist", "children" => [
          { "id" => documents.draft.id, "children" => [] },
        ] },
      ])

      result = SpaceBlueprint.render_as_hash(space, view: :with_documents)

      expect(result[:documents]).to eq([
        {
          id: documents.draft.id,
          npi: documents.draft.id,
          title: documents.draft.title,
          icon: nil,
          color: nil,
          children: [],
        },
      ])
    end

    it "emits the color name, or nil, for each document" do
      documents.draft.update!(color: "indigo")
      space = spaces.is_default
      space.update!(hierarchy: [
        { "id" => documents.draft.id, "children" => [
          { "id" => documents.published.id, "children" => [] },
        ] },
      ])

      result = SpaceBlueprint.render_as_hash(space, view: :with_documents)

      expect(result[:documents].first[:color]).to eq("indigo")
      expect(result[:documents].first[:children].first).to include(color: nil)
    end

    it "returns an empty tree when every entry is orphaned" do
      space = spaces.is_default
      space.update!(hierarchy: [{ "id" => "does-not-exist", "children" => [] }])

      result = SpaceBlueprint.render_as_hash(space, view: :with_documents)

      expect(result[:documents]).to eq([])
    end
  end
end
