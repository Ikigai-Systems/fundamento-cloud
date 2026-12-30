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

  describe "view :v2" do
    before { seed "cases/documents/with_content" }

    let(:document) { documents.draft }

    it "reads a draft live, with the content as Markdown carrying every block id" do
      result = described_class.render_as_hash(document, view: :v2, source: :saved, parents: {document.id => "parent-1"})

      expect(result).to include(id: document.id, space_id: document.space_id, parent_id: "parent-1", source: "live", sync_version: document.sync_version, attachments: [], tags: [])
      expect(result[:content]).to include(format: "markdown")
      expect(result[:content][:body]).to include("Welcome in your space!").and(match(/ \^[\w-]+/))
    end

    it "gives blocks for format :blocks, and only the commented blocks' ids when asked for no ids" do
      blocks = described_class.render_as_hash(document, view: :v2, source: :live, format: :blocks)[:content]
      expect(blocks).to include(format: "blocks")
      expect(blocks[:body]).to be_an(Array)

      plain = described_class.render_as_hash(document, view: :v2, source: :live, block_ids: false)[:content][:body]
      expect(plain).not_to match(/ \^[\w-]+/)
    end

    it "leaves the sync_version out of a saved version, which is not what the editors see" do
      document.versions.create!(content_blocks: [{"id" => "a", "type" => "paragraph", "content" => []}], created_by: users.pawel)

      result = described_class.render_as_hash(document.reload, view: :v2, source: :saved)

      expect(result).to include(source: "saved_version")
      expect(result).not_to have_key(:sync_version)
    end
  end
end
