require "rails_helper"

# The whole-archive assertion: export a tenant, delete it, put it back, export again, and
# require the two archives to agree table by table.
#
# Every other spec here checks one thing at a time against a sparse dataset. This one is the only
# thing that would notice a table being silently dropped, a column arriving mangled, or a
# reference pointing somewhere new -- which is how all three of the bugs this work has produced
# so far actually presented.
RSpec.describe "tenant archive round trip" do
  # Deliberately every table a fixture or the seed fills: the point of this spec is breadth, and a
  # table with no rows proves nothing about its restore path.
  before { seed "cases/tables/with_data", "cases/tables/change_events", "cases/visitors/last_opened", "cases/auth/api_tokens", "cases/auth/pending_invitation", "cases/auth/oauth_grant", "cases/memberships/settings", "cases/imports/sessions", "cases/imports/files", "cases/attachments/on_documents", "cases/attachments/stored_file", "cases/automations/webhooks", "cases/automations/webhook_runs", "cases/documents/with_content", "cases/documents/with_version", "cases/documents/with_mentions", "cases/documents/with_editing_sessions" }
  before { seed "cases/tags/catalog", "cases/documents/tagged", "cases/documents/with_comment", "cases/documents/with_reactions",
                "cases/spaces/with_direct_members", "cases/teams/with_members", "cases/teams/in_space", "cases/documents/with_public_link", "cases/documents/starred" }

  let(:organization) { organizations.is }

  # Columns no fixture sets, but a restore has to carry: the one a second pass fills in
  # (RestoreOrder::DEFERRED), and a reference to a version, whose id is reassigned.
  before do
    spaces.is_default.update!(home_document: documents.draft)
    document_editing_sessions.session_pawel_published.update!(version: versions.published_version_1)
  end

  # Columns whose value cannot survive a round trip by design, and why.
  #
  #   id on an integer-keyed table -- dropped on insert so the sequence reassigns it.
  #   a REDACTED column            -- never in the archive in the first place.
  def volatile_columns(table)
    columns = Tenant::ExportBuilder::REDACTED.fetch(table, []).dup
    columns << "id" if integer_keyed?(table)
    columns
  end

  # An IdMap::REMAPPED column holds a reassigned id, so its *value* changes -- but what it points
  # at must not. Each is replaced by the row it resolves to within the same archive, so a
  # reference left holding the archived id compares as dangling instead of being ignored.
  def resolve_references(reader, table, rows)
    Tenant::IdMap::REMAPPED.each do |from_table, column, to_table|
      next unless from_table == table

      targets = reader.each_row(to_table).to_h { |row| [row["id"].to_s, row.except(*volatile_columns(to_table))] }

      rows.each do |row|
        next if row[column].nil?

        row[column] = targets.fetch(row[column].to_s) { "dangling #{to_table}##{row[column]}" }
      end
    end

    rows
  end

  def integer_keyed?(table)
    ActiveRecord::Base.connection.columns(table).find { |c| c.name == "id" }&.type == :integer
  end

  # table => rows in a deterministic order. Sorted on a rendered key rather than the hash
  # itself, because rows carry nils and mixed types and Array#<=> gives up on those.
  def contents(reader)
    reader.tables.to_h do |table|
      volatile = volatile_columns(table)
      rows = resolve_references(reader, table, reader.each_row(table).map { |row| row.except(*volatile) })

      [table, rows.sort_by { |row| row.sort.map { |key, value| "#{key}=#{value.inspect}" }.join("\x1f") }]
    end
  end

  def export
    builder = Tenant::ExportBuilder.new(organization).build
    begin
      yield Tenant::ExportReader.new(builder.io)
    ensure
      builder.io&.close!
    end
  end

  it "puts a deleted tenant back exactly as it was" do
    before_rows = export { |reader| contents(reader) }

    expect(before_rows.values.sum(&:size)).to be > 50,
      "the test data is too sparse for this to mean anything"

    result = export do |reader|
      organization.destroy!
      Tenant::RestoreService.new(organization: organization, reader: reader).call
    end

    after_rows = export { |reader| contents(reader) }

    # Compared per table so a failure names the table rather than dumping the whole archive.
    expect(after_rows.keys).to match_array(before_rows.keys)

    before_rows.each do |table, rows|
      next if result.withheld.key?(table)

      expect(after_rows[table]).to eq(rows), "#{table} did not survive the round trip"
    end

    # The exceptions, and they are deliberate: a credential whose secret the archive drops
    # cannot come back, so the restore withholds the whole table and says so. Asserted here
    # rather than quietly excluded, because the day this list grows is a day somebody should
    # have to think about it.
    expect(result.withheld.keys)
      .to match_array(%w[api_tokens devise_invitations oauth_access_grants oauth_access_tokens])

    result.withheld.each_key do |table|
      expect(before_rows.fetch(table)).to be_present, "#{table} had no rows to withhold"
      expect(result.inserted[table].to_i).to eq(0), "#{table} was put back without its secret"
    end
  end

  it "withholds every table whose secret the export redacts, not just the ones that would fail to insert" do
    export do |reader|
      plan = Tenant::RestorePlanner.new(organization: organization, reader: reader).call
      carried = reader.tables.select { |table| reader.each_row(table).any? }

      expect(plan.withheld.keys).to match_array(Tenant::ExportBuilder::REDACTED.keys & carried)
    end
  end

  it "keeps the color of a colored document and table" do
    documents.draft.update!(color: "indigo")
    tables.projects.update!(color: "lime")

    export do |reader|
      organization.destroy!
      Tenant::RestoreService.new(organization: organization, reader: reader).call
    end

    expect(Document.find(documents.draft.id).color).to eq("indigo")
    expect(Table.find(tables.projects.id).color).to eq("lime")
  end

  # The property the whole matching apparatus exists for. A restore that is not idempotent is a
  # restore nobody can run twice, and an operator working an incident will run it twice.
  it "inserts nothing the second time it is run" do
    export do |reader|
      organization.destroy!
      Tenant::RestoreService.new(organization: organization, reader: reader).call
    end

    second = export do |reader|
      Tenant::RestoreService.new(organization: organization, reader: reader).call
    end

    inserted = second.inserted.reject { |_, count| count.to_i.zero? }

    expect(inserted).to eq({}),
      "a second restore duplicated rows in #{inserted.keys.join(', ')}"
  end

  # Phase A's result, stated as a test. The moment a table arrives with an integer key and no
  # unique index, a restore starts duplicating it instead of recognising it -- silently.
  it "can match every table in the archive" do
    export do |reader|
      plan = Tenant::RestorePlanner.new(organization: organization, reader: reader).call

      expect(plan.unmatchable).to eq([]),
        "a restore cannot recognise rows in #{plan.unmatchable.join(', ')}; " \
        "see .claude/rules/tenant-archive.md"
    end
  end
end
