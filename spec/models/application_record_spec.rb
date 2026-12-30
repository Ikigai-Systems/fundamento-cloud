require "rails_helper"

RSpec.describe ApplicationRecord do
  # A raw dump of a record carries every column, including ones added later that
  # must stay private. Call sites name their fields or render a Blueprint.
  describe "serialization" do
    let(:user) { users.pawel }

    it "refuses to serialize a record without naming its fields" do
      expect { user.as_json }.to raise_error(SerializationGuard::UnnamedFields, /User serialized without naming its fields/)
      expect { user.to_json }.to raise_error(SerializationGuard::UnnamedFields)
      expect { user.serializable_hash }.to raise_error(SerializationGuard::UnnamedFields)
    end

    it "serializes the fields it is asked for" do
      expect(user.as_json(only: [:id, :first_name]).keys).to match_array(%w[id first_name])
    end

    it "keeps working through a Blueprint" do
      expect(UserBlueprint.render_as_hash(user, view: :api).keys).to include(:id, :email)
    end

    it "can be switched off for the end-to-end test harness, and only inside the block" do
      SerializationGuard.off { expect(user.as_json).to include("id" => user.id) }

      expect { user.as_json }.to raise_error(SerializationGuard::UnnamedFields)
    end
  end
end
