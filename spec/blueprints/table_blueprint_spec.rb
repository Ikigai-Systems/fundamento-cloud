require "rails_helper"

RSpec.describe TableBlueprint do
  let(:table) { spaces.hc_default.tables.create!(organization: organizations.hc, name: "📊 Metrics", color: "blue") }

  it "names its fields" do
    expect(described_class.render_as_hash(table).keys).to match_array(
      %i[id name color space_id archived created_at updated_at icon]
    )
  end

  describe "view :react" do
    it "adds the name as typed into the editor and the organization" do
      result = described_class.render_as_hash(table, view: :react)

      expect(result).to include(
        id: table.id,
        name: "Metrics",
        icon: {type: "emoji", value: "📊"},
        color: "blue",
        title_for_editing: "📊 Metrics",
        organization_id: organizations.hc.id,
        space_id: spaces.hc_default.id,
        archived: false,
      )
    end
  end
end
