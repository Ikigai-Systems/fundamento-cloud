require "rails_helper"

RSpec.describe "Api::V1::AutomationInvocations", type: :request do
  let(:manager) { users.pawel }
  let(:organization) { organizations.hc }
  let(:space) { spaces.hc_default }
  let(:organization_membership) { organization_memberships.om_hc_pawel }

  let(:webhook_body) { JSON.parse(File.read(Rails.root.join("spec/fixtures/files/formula/metabase-webhook.json"))) }

  let!(:api_token) do
    ApiToken.create!(
      organization: organization,
      organization_membership: organization_membership,
      title: "Test API Token",
    )
  end

  let!(:table) do
    space.tables.create!(
      organization: organization,
      name: "Test Table",
      id: "id",
    )
  end

  let!(:column_npi_column) do
    table.columns.create!(
      organization: organization,
      name: "column_npi",
      id: "column_npi",
      kind: 0,
      previous_column: nil,
    )
  end

  let!(:another_npi_column) do
    table.columns.create!(
      organization: organization,
      name: "another_npi",
      id: "another_npi",
      kind: 0,
      previous_column: column_npi_column,
    )
  end

  let(:automation) do
    space.automations.create!(
      organization: organization,
      title: "Webhook Automation",
      kind: "webhook",
      formula: 'ForEach(Dig([WebhookBody], "data", "raw_data", "rows"), AddRow("id", "column_npi", First(CurrentValue), "another_npi", Last(CurrentValue)))',
    )
  end

  describe "POST /api/v1/automations/:automation_npi/invocations" do
    context "with valid webhook data" do
      it "creates an invocation and enqueues the job" do
        expect {
          post api_v1_automation_invocations_path(automation.id),
            params: webhook_body.to_json,
            headers: {
              "Content-Type" => "application/json",
              "Authorization" => "Bearer #{api_token.encrypted_token}",
            }
        }.to change(AutomationInvocation, :count).by(1)

        expect(response).to have_http_status(:created)

        # Webhook URLs are saved in other systems and never go away, so v1 does not announce a sunset here.
        expect(response.headers).not_to include("Deprecation", "Sunset")

        json_response = JSON.parse(response.body)
        expect(json_response["id"]).to be_present

        invocation = AutomationInvocation.last
        expect(invocation.automation).to eq(automation)
        expect(invocation.organization).to eq(organization)
        expect(invocation.space).to eq(space)
        expect(invocation.kind).to eq("webhook")
        expect(invocation.formula).to eq(automation.formula)
        expect(invocation.webhook).to eq(webhook_body.to_json)

        # Verify job was enqueued
        expect(AutomationInvocationJob).to have_been_enqueued.with(invocation)
      end
    end

    describe "who may trigger it" do
      before { seed "cases/automations/webhooks" }

      def token_for(membership)
        ApiToken.create!(organization: membership.organization, organization_membership: membership, title: "Webhook")
      end

      def trigger(automation_id, membership)
        post api_v1_automation_invocations_path(automation_id),
          params: { "test" => 1 }.to_json,
          headers: {
            "Content-Type" => "application/json",
            "Authorization" => "Bearer #{token_for(membership).encrypted_token}",
          }
      end

      it "does not find an automation of another organization" do
        expect {
          trigger(automations.hc_webhook_automation.id, organization_memberships.om_is_stefan)
        }.not_to change(AutomationInvocation, :count)

        expect(response).to have_http_status(:not_found)
        expect(AutomationInvocationJob).not_to have_been_enqueued
      end

      it "refuses a member who cannot edit the automation's space" do
        expect {
          trigger(automations.hc_restricted_automation.id, organization_memberships.om_hc_maria)
        }.not_to change(AutomationInvocation, :count)

        expect(response).to have_http_status(:forbidden)
        expect(AutomationInvocationJob).not_to have_been_enqueued
      end

      it "accepts a member who can edit the automation's space" do
        expect {
          trigger(automations.hc_webhook_automation.id, organization_memberships.om_hc_maria)
        }.to change(AutomationInvocation, :count).by(1)

        expect(response).to have_http_status(:created)
        expect(AutomationInvocation.last.run_as).to eq(organization_memberships.om_hc_maria)
      end
    end
  end
end
