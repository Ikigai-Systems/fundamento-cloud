# Opt-in: one webhook run of "Test Webhook". Depends on `core` and `cases/automations/webhooks`. Nothing
# references these rows; only the tenant round trip seeds them.

automation_invocations.create :is_webhook_run, id: "inv_is_one", organization: organizations.is, automation: automations.is_webhook_automation, space: spaces.is_default, run_as: organization_memberships.om_is_pawel, kind: :webhook, formula: "=1+1", webhook: '{"ref":"main"}', result: "2", invoked_at: 30.minutes.ago
