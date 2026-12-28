# Opt-in: webhook automations, one in each organization plus one in a restricted space. Depends on `core`.

automations.create :hc_webhook_automation, id: "hcwebhook1", organization: organizations.hc, space: spaces.hc_default, title: "Webhook Automation", kind: :webhook, formula: "1 + 1"
automations.create :hc_restricted_automation, id: "hcrestr1", organization: organizations.hc, space: spaces.hc_restricted, title: "Restricted Automation", kind: :webhook, formula: "2 + 2"
automations.create :is_webhook_automation, id: "iswebhook1", organization: organizations.is, space: spaces.is_default, title: "Test Webhook", kind: :webhook, formula: "Concatenate('Hello', ' ', 'World')"
