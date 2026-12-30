require "rails_helper"

RSpec.describe UserBlueprint do
  describe "view :react" do
    it "uses camelCase keys, because the editor takes them as they are" do
      result = described_class.render_as_hash(users.pawel, view: :react)

      expect(result.keys).to match_array(%i[id email firstName lastName organizationRole createdAt updatedAt])
      expect(result).to include(email: users.pawel.email, firstName: users.pawel.first_name)
    end

    it "never carries what signs a user in" do
      users.pawel.update_columns(session_token: "a-session-token")

      expect(described_class.render(users.pawel, view: :react)).not_to include("a-session-token")
    end
  end
end
