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

Dev seeds (`db/seeds`, see `seeds.md`) are a different dataset with their own setup. Specs and E2E
never load them: `Oaken.lookup_paths` is `["spec/seeds"]` only, and the dev seeds are not in the E2E image.

## Layout

- `spec/seeds/core.rb` is seeded once before the suite (`rails_helper.rb`), or by `cy.appScenario("oaken_core")`.
  It loads `people` (4 users, 3 organizations), `base` (memberships, 8 spaces) and `documents` (two
  documents). Layers: `oaken_people` and `oaken_base` seed only the lower ones.
- `spec/seeds/cases/*.rb` are opt-in data for one feature. Seed them in the spec that needs them.
- `spec/seeds/setup.rb` holds the defaults and helpers (confirmed users, `create_seed` helpers that set
  `seeding: true` so an organization, space or table skips its creation callback, `register` lines,
  `without_table_change_events`).

## Reading and seeding

```ruby
RSpec.describe TeamPolicy do
  before { seed "cases/teams/with_members" }                      # opt-in data, once per spec

  let(:team) { teams.hc_administrators }             # read a record by its label
  let(:user) { users.pawel }
end
```

- Read by label: `users.pawel`, `organizations.is`, `organization_memberships.om_is_pawel`. A model in
  a namespace has a prefixed stash: `tables` is `Table`, `tables_columns` is `Tables::Column`.
- Seed each case **once per spec**. A nested `before` repeating a case an enclosing block already
  seeded fails the uniqueness validations, and so do two adjacent `before { seed }` lines naming the
  same case. Put every case for the spec in one `before { seed "cases/a", "cases/b" }`.
- A case that needs another says so in its header comment (`Depends on core and cases/tags/catalog`). Seed
  the dependency first, in the same call.
- `core` stays minimal. A spec that assumes a record does not exist breaks when core grows, so put
  unusual or heavy data in a case, never in core.

## Cypress

```js
cy.app("clean");
cy.appScenario("oaken_core");
cy.appScenario("oaken_cases", { cases: ["documents/with_version", "documents/with_public_link"] });
```

`oaken_core` also rebuilds each space's hierarchy, which the sidebar needs and seeds do not
produce. Pass the case names to `oaken_cases` once per `beforeEach`, not in several calls.

The E2E server loads `spec/seeds/setup.rb` once per process. After editing it, restart the website
container or the old setup stays in effect.

## Differences from fixtures

Records are created through the models, so callbacks, validations and encryption run and derived
rows appear. That is the point, and it has costs:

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

## Adding or changing data

- New data a spec needs: add a case under `spec/seeds/cases/` and seed it. Do not extend `core`
  unless nearly every spec needs it.
- Keep the record labels short and stable. Explicit string ids (`id: "is_default"`) are for rows
  that must match a literal id elsewhere (tokens, URLs).
- A migration or tenant spec that needs broken or unsupported data creates valid rows first and
  breaks them with `update_columns`, or uses `insert_all`/`upsert`, as before.
- Check a new case against what it replaces by counting rows, and run the full suite: a case seeded
  into many specs shows its side effects there.
