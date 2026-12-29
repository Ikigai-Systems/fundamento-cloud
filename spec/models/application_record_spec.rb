require "rails_helper"

RSpec.describe ApplicationRecord do
  # A raw dump of a record carries every column, including ones added later that
  # must stay private. Call sites name their fields or render a Blueprint.
  describe "serialization" do
    let(:user) { users.pawel }

    it "refuses to serialize a record without naming its fields" do
      expect { user.as_json }.to raise_error(ApplicationRecord::UnnamedFieldsSerialization, /User serialized without naming its fields/)
      expect { user.to_json }.to raise_error(ApplicationRecord::UnnamedFieldsSerialization)
      expect { user.serializable_hash }.to raise_error(ApplicationRecord::UnnamedFieldsSerialization)
    end

    it "serializes the fields it is asked for" do
      expect(user.as_json(only: [:id, :first_name]).keys).to match_array(%w[id first_name])
    end

    it "keeps working through a Blueprint" do
      expect(UserBlueprint.render_as_hash(user, view: :api).keys).to include(:id, :email)
    end

    it "can be switched off for the end-to-end test harness, and only inside the block" do
      ApplicationRecord.without_serialization_guard { expect(user.as_json).to include("id" => user.id) }

      expect { user.as_json }.to raise_error(ApplicationRecord::UnnamedFieldsSerialization)
    end

    it "is on in the environments the specs run in (test for RSpec, e2e for Cypress) and nowhere else" do
      expect(ApplicationRecord::GUARDED_ENVIRONMENTS).to contain_exactly("test", "e2e")
      expect(ApplicationRecord::GUARDED_ENVIRONMENTS).not_to include("development", "production", "standalone")
    end

    it "allows every call outside the test suite, where to_json is called from places we do not control" do
      allow(ApplicationRecord).to receive(:unnamed_serialization_guard).and_return(false)
      allow(Sentry).to receive(:capture_exception)

      expect(user.as_json).to include("id" => user.id)
      expect(Sentry).not_to have_received(:capture_exception)
    end
  end
end
