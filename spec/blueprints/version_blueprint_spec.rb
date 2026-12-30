require "rails_helper"

RSpec.describe VersionBlueprint do
  it "names its fields" do
    version = documents.draft.versions.create!(content_blocks: [], created_by: users.pawel)

    expect(described_class.render_as_hash(version).keys).to match_array(
      %i[sequential_id content_blocks document_id created_at updated_at]
    )
  end
end
