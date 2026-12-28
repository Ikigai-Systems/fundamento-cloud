---
paths:
  - "spec/**/*.rb"
  - "spec/e2e/**"
---

# Test data (Oaken)

Specs and Cypress read their data from one Oaken dataset in `spec/seeds/`. There are no YAML
fixtures: do not add `spec/fixtures/*.yml`, `fixtures :x` lines, `x(:label)` accessors or
`cy.appFixtures`. Factories are not used either. (`spec/fixtures/files` stays: it holds files for
`file_fixture`, not records.)

## Layout

- `spec/seeds/core.rb` is seeded once before the suite (`rails_helper.rb`), or by `cy.appScenario("core")`.
  `core` stays minimal: a spec that assumes a record does not exist breaks when core grows, so put
  unusual or heavy data in a case.
- `spec/seeds/cases/**/*.rb` are opt-in data for one feature. Seed them in the spec that needs them.
- `spec/seeds/setup.rb` holds the defaults and helpers; read it before adding a model to the dataset.

## Reading and seeding

```ruby
RSpec.describe TeamPolicy do
  before { seed "cases/teams/with_members" }   # opt-in data

  let(:team) { teams.hc_administrators }       # read a record by its label
  let(:user) { users.pawel }
end
```

- A model in a namespace has a prefixed stash: `tables` is `Table`, `tables_columns` is `Tables::Column`.
- Seed each case **once per spec**. A nested `before` repeating a case an enclosing block already
  seeded fails the uniqueness validations, and so do two adjacent `before { seed }` lines naming the
  same case. Put every case for the spec in one `before { seed "cases/a", "cases/b" }`.
- A case that needs another one needs it seeded first, in the same call.
- A bundle (such as `cases/tables/with_data`) seeds its own layers. Never seed it together with them.

## Cypress

```js
cy.app("clean");
cy.appScenario("core");
cy.appScenario("cases", { cases: ["documents/with_version", "documents/with_public_link"] });
```

`core` also rebuilds each space's hierarchy, which the sidebar needs and seeds do not
produce. Pass the case names to `cases` once per `beforeEach`, not in several calls.

- The E2E server loads `spec/seeds/setup.rb` once per process. After editing it, restart the website
  container or the old setup stays in effect.
- The E2E image bakes in the app code. After a model change, rebuild it (`bin/dev-e2e up`); copying
  seed files into the container is not enough.
- A document's DOM id (`#document_one`) comes from its record id, not its Ruby label. Renaming a
  label never changes a selector, and the Rails suite cannot catch a selector mistake.

## Gotchas

Records are created through the models, so callbacks, validations and encryption run and derived
rows appear:

- **Side effects.** Seeding writes audit rows, and some models broadcast or enqueue on commit. A
  spec that counts or captures them (a Turbo stream, `have_enqueued_job`) clears or ignores what
  the seed produced (see `ObjectComment`'s "reloading what shows it" examples).
- **Derived rows.** Saving a `Version` records its `document_blocks`; creating table content records
  change events unless wrapped in `without_table_change_events`. Do not seed the derived rows yourself.
- **Credentials.** Doorkeeper replaces a token passed to `create` with a random one and stores only
  digests, so `cases/auth/oauth_grant` inserts the grant and token with `upsert`. Use `upsert` or `insert` when a
  row must hold exact values.
- **Class lookup.** Oaken guesses the class from the table name and tries `Object::Tag` for
  `object_tags`, which Ruby resolves to `::Tag`. Models like `ObjectTag` and classes outside their
  table name's namespace (`DeviseInvitable::Invitation`, `Doorkeeper::*`) are `register`ed in
  `spec/seeds/setup.rb`. Add a `register` line for a new `Object*` model.

Explicit string ids (`id: "is_default"`) are for rows that must match a literal id elsewhere
(tokens, URLs). A migration or tenant spec that needs broken or unsupported data creates valid rows
first and breaks them with `update_columns`, or uses `insert_all`/`upsert`.
