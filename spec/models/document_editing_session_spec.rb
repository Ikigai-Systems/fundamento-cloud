require "rails_helper"

RSpec.describe DocumentEditingSession, type: :model do
  before { seed "cases/documents/with_editing_sessions" }

  describe "associations" do
    let(:session) { document_editing_sessions.session_pawel_draft }

    it "belongs to a document" do
      expect(session.document).to eq(documents.draft)
    end

    it "belongs to a member (organization membership)" do
      expect(session.member).to eq(organization_memberships.om_is_pawel)
    end

    it "optionally belongs to a version" do
      expect(session.version).to be_nil
    end
  end

  describe "NPI primary key" do
    let(:session) { document_editing_sessions.session_pawel_draft }

    it "has a string id" do
      expect(session.id).to be_a(String)
    end
  end

  describe ".editors" do
    it "returns only sessions where edited is true" do
      editors = DocumentEditingSession.where(document: documents.draft).editors
      expect(editors).to include(document_editing_sessions.session_pawel_draft)
      expect(editors).not_to include(document_editing_sessions.session_stefan_draft)
    end
  end

  describe ".unlinked" do
    it "returns only sessions with no version" do
      unlinked = DocumentEditingSession.unlinked
      expect(unlinked).to include(document_editing_sessions.session_pawel_published)
    end
  end
end
