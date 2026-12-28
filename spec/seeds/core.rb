# Shared test dataset, seeded once per suite (spec/rails_helper.rb): people, base, documents.
# Keep it minimal: specs that need more load an opt-in case with `seed "cases/<name>"`. E2E loads
# the layers a spec needs through the scenarios `oaken_people`, `oaken_base` and `oaken_core`.

Oaken.loader.seed "people", "base", "documents"
