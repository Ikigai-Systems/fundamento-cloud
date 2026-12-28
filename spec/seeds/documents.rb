# Layer 3: two documents in the default Ikigai space, on top of `base`. Scenario `oaken_core`.

documents.create :one, id: "one", title: "One", organization: organizations.is, space: spaces.is_default
documents.create :two, id: "two", title: "Two", organization: organizations.is, space: spaces.is_default
