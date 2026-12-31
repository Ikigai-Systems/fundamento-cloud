require "rails_helper"

RSpec.describe ImportSessionPolicy, type: :model do
  before { seed "cases/spaces/with_direct_members" }

  let(:org) { organizations.hc }
  let(:owner) { organization_memberships.om_hc_maria }
  let(:manager) { organization_memberships.om_hc_pawel }
  let(:other_member) { organization_memberships.om_hc_stefan }

  # An import lists the paths, sizes and checksums of everything it uploaded, so it is as
  # private as the space it imports into. Anyone in the organization could read one, including
  # imports into private spaces they cannot open.
  let!(:session) do
    ImportSession.create!(organization: org, space: spaces.hc_default, organization_membership: owner)
  end

  def context_for(membership)
    PolicyUserContext.new(membership.user, membership.organization)
  end

  def visible_to(membership)
    described_class::Scope.new(context_for(membership), org.import_sessions).resolve
  end

  describe "#show?" do
    it "allows the member who started the import" do
      expect(described_class.new(context_for(owner), session).show?).to be(true)
    end

    it "allows a manager" do
      expect(described_class.new(context_for(manager), session).show?).to be(true)
    end

    it "denies any other member" do
      expect(described_class.new(context_for(other_member), session).show?).to be(false)
    end
  end

  # An import creates documents and attachments in the space, so it needs what creating them
  # by hand needs: the right to change the space, not only to see it.
  describe "importing into a space the member can see but not change" do
    let(:read_only_space) { org.spaces.create!(name: "Read only", access_mode: :restricted) }
    let(:archived_space) { org.spaces.create!(name: "Closed", access_mode: :public, archived: true) }

    def import_into(space, membership)
      ImportSession.new(organization: org, space: space, organization_membership: membership)
    end

    it "denies creating one to a member of the organization who is not in a restricted space" do
      expect(described_class.new(context_for(other_member), import_into(read_only_space, other_member)).create?).to be(false)
    end

    it "denies continuing one whose owner has since lost the space" do
      started = ImportSession.create!(organization: org, space: read_only_space, organization_membership: other_member)

      expect(described_class.new(context_for(other_member), started).update?).to be(false)
    end

    it "denies a member an archived space, which only a manager may change" do
      expect(described_class.new(context_for(other_member), import_into(archived_space, other_member)).create?).to be(false)
    end

    it "lets a member open the form that starts an import, which has no space yet" do
      form = org.import_sessions.new

      expect(described_class.new(context_for(other_member), form).create?).to be(true)
    end

    it "allows a manager anywhere, and a member of a public space" do
      expect(described_class.new(context_for(manager), import_into(read_only_space, manager)).create?).to be(true)
      expect(described_class.new(context_for(other_member), import_into(spaces.hc_default, other_member)).create?).to be(true)
    end
  end

  describe "Scope" do
    it "shows a member only their own imports" do
      expect(visible_to(owner)).to include(session)
      expect(visible_to(other_member)).not_to include(session)
    end

    it "shows a manager every import in the organization" do
      expect(visible_to(manager)).to include(session)
    end
  end
end
