require "rails_helper"

RSpec.describe "Api::V2::AutomationInvocations", type: :request do
  let(:organization) { organizations.hc }
  let(:space) { spaces.hc_default }
  let(:membership) { organization_memberships.om_hc_pawel }
  let(:token) { ApiToken.create!(organization: organization, organization_membership: membership, title: "v2 automations spec") }
  let(:headers) { {"Authorization" => "Bearer #{token.encrypted_token}"} }

  let(:automation) do
    space.automations.create!(organization: organization, title: "Webhook Automation", kind: "webhook", formula: "1 + 1")
  end
  let(:path) { "/api/v2/automations/#{automation.id}/invocations" }

  describe "POST /api/v2/automations/:automation_id/invocations" do
    it "queues the run, answers 202 with the invocation and where to follow it" do
      expect {
        post path, params: {hello: "world"}.to_json, headers: headers.merge("Content-Type" => "application/json")
      }.to have_enqueued_job(AutomationInvocationJob)

      expect(response).to have_http_status(:accepted)
      invocation = automation.invocations.last
      expect(response.parsed_body).to include("id" => invocation.id, "state" => "queued", "result" => nil)
      expect(response.headers["Location"]).to end_with("#{path}/#{invocation.id}")
      expect(invocation.webhook).to eq('{"hello":"world"}')
      expect(invocation.run_as).to eq(membership)
    end

    it "passes a body that isn't JSON through as it is" do
      post path, params: "plain text payload", headers: headers.merge("Content-Type" => "text/plain")

      expect(response).to have_http_status(:accepted)
      expect(automation.invocations.last.webhook).to eq("plain text payload")
    end

    it "answers a body that doesn't parse as its Content-Type says with a 400 problem" do
      post path, params: "{not json", headers: headers.merge("Content-Type" => "application/json")

      expect(response).to have_http_status(:bad_request)
      expect(response.media_type).to eq("application/problem+json")
      expect(response.parsed_body["type"]).to end_with("/invalid-body")
    end

    it "answers 422, not 412, for an automation that isn't a webhook" do
      allow_any_instance_of(Automation).to receive(:webhook?).and_return(false)

      post path, params: "{}", headers: headers.merge("Content-Type" => "application/json")

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body["type"]).to end_with("/automation-not-invocable")
      expect(automation.invocations.count).to eq(0)
    end

    it "runs once for a delivery that is retried with the same Idempotency-Key" do
      keyed = headers.merge("Content-Type" => "application/json", "Idempotency-Key" => "delivery-1")

      expect {
        2.times { post path, params: "{}", headers: keyed }
      }.to change { automation.invocations.count }.by(1)
      expect(response.headers["Idempotent-Replayed"]).to eq("true")
    end

    it "does not log what the request carried, even in debug mode" do
      automation.update!(debug_at: Time.current)
      messages = []
      allow(Rails.logger).to receive(:info) { |message = nil, &block| messages << (message || block&.call).to_s }

      post path, params: {secret: "payload-secret"}.to_json, headers: headers.merge("Content-Type" => "application/json")

      expect(messages.join("\n")).to include("Received webhook automation request")
      expect(messages.join("\n")).not_to include("payload-secret")
    end

    it "answers 404 for an automation in another organization, and 403 without the write scope" do
      other = organizations.is.spaces.first.automations.create!(organization: organizations.is, title: "Other", kind: "webhook", formula: "1")
      post "/api/v2/automations/#{other.id}/invocations", params: "{}", headers: headers.merge("Content-Type" => "application/json")
      expect(response).to have_http_status(:not_found)

      read_only = ApiToken.create!(organization: organization, organization_membership: membership, title: "read only", scopes: %w[read])
      post path, params: "{}", headers: {"Authorization" => "Bearer #{read_only.encrypted_token}", "Content-Type" => "application/json"}
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe "GET /api/v2/automations/:automation_id/invocations/:id" do
    let(:invocation) do
      automation.invocations.create!(organization: organization, space: space, run_as: membership, kind: "webhook", formula: "1 + 1", webhook: "{}")
    end

    it "is queued until it has run" do
      get "#{path}/#{invocation.id}", headers: headers

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include("id" => invocation.id, "state" => "queued", "invoked_at" => nil)
    end

    it "is completed with its result once it has run, and failed when the result is an error" do
      invocation.update!(invoked_at: Time.current, result: {result: 2, commands: []}.to_json)
      get "#{path}/#{invocation.id}", headers: headers
      expect(response.parsed_body).to include("state" => "completed", "result" => {"result" => 2, "commands" => []})

      invocation.update!(result: {error: "boom"}.to_json)
      get "#{path}/#{invocation.id}", headers: headers
      expect(response.parsed_body).to include("state" => "failed", "result" => {"error" => "boom"})
    end

    it "answers 404 for an invocation of another automation" do
      other = space.automations.create!(organization: organization, title: "Another", kind: "webhook", formula: "1")

      get "/api/v2/automations/#{other.id}/invocations/#{invocation.id}", headers: headers

      expect(response).to have_http_status(:not_found)
    end
  end

  # What the v1 specs pinned that a v2 client relies on as well.
  describe "what v1 already did" do
    before { seed "cases/automations/webhooks" }

    let(:automation) { space.automations.create!(organization: organization, title: "Metabase", kind: "webhook", formula: "1 + 1") }
    let(:webhook_body) { {"data" => {"raw_data" => {"rows" => [["a", "b"]]}}, "alert" => {"id" => 7}} }

    def trigger(automation_id, as:)
      sender = ApiToken.create!(organization: as.organization, organization_membership: as, title: "Webhook")
      post "/api/v2/automations/#{automation_id}/invocations", params: {"test" => 1}.to_json,
        headers: {"Content-Type" => "application/json", "Authorization" => "Bearer #{sender.encrypted_token}"}
    end

    it "records what it was given and runs exactly that invocation" do
      expect {
        post path, params: webhook_body.to_json, headers: headers.merge("Content-Type" => "application/json")
      }.to change(AutomationInvocation, :count).by(1)

      invocation = AutomationInvocation.last
      expect(invocation).to have_attributes(automation: automation, organization: organization, space: space, kind: "webhook", formula: automation.formula, webhook: webhook_body.to_json)
      expect(AutomationInvocationJob).to have_been_enqueued.with(invocation)
    end

    it "does not find an automation of another organization, and leaves nothing behind" do
      expect { trigger(automations.hc_webhook_automation.id, as: organization_memberships.om_is_stefan) }.not_to change(AutomationInvocation, :count)

      expect(response).to have_http_status(:not_found)
      expect(AutomationInvocationJob).not_to have_been_enqueued
    end

    it "refuses a member who can see the automation's space but not change it" do
      expect { trigger(automations.hc_restricted_automation.id, as: organization_memberships.om_hc_maria) }.not_to change(AutomationInvocation, :count)

      expect(response).to have_http_status(:forbidden)
      expect(response.media_type).to eq("application/problem+json")
      expect(AutomationInvocationJob).not_to have_been_enqueued
    end

    it "accepts a member who can change the automation's space, and runs it as them" do
      expect { trigger(automations.hc_webhook_automation.id, as: organization_memberships.om_hc_maria) }.to change(AutomationInvocation, :count).by(1)

      expect(response).to have_http_status(:accepted)
      expect(AutomationInvocation.last.run_as).to eq(organization_memberships.om_hc_maria)
    end
  end
end
