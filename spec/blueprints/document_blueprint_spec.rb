require "rails_helper"

RSpec.describe DocumentBlueprint do
  describe "view :react" do
    it "carries the title with its icon and colour, and the title as typed into the editor" do
      document = documents.draft
      document.update!(title: "🔥 Roadmap", color: "teal")

      result = described_class.render_as_hash(document.reload, view: :react)

      expect(result).to include(
        id: document.id,
        title: "Roadmap",
        icon: {type: "emoji", value: "🔥"},
        color: "teal",
        title_for_editing: "🔥 Roadmap",
      )
    end

    it "does not carry the content or the sync state" do
      result = described_class.render_as_hash(documents.draft, view: :react)

      expect(result.keys).not_to include(:content, :sync_version)
    end
  end
end
