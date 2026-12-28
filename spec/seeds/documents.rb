# Layer 3: two documents in the default Ikigai space, on top of `base`. Scenario `oaken_core`.
#
# `draft` has never been published (no version); `published` has a version once `cases/versions` is
# seeded. The ids stay "one" and "two" because they appear in URLs and in the Cypress specs.

documents.create :draft, id: "one", title: "One", organization: organizations.is, space: spaces.is_default
documents.create :published, id: "two", title: "Two", organization: organizations.is, space: spaces.is_default
