class DocumentBlueprint < Blueprinter::Base
  # The blocks as Markdown. Every block ends with its " ^id" marker when +all_block_ids+, otherwise
  # only the blocks that have comments do, so a client that sends the document back keeps them.
  def self.markdown_for(document, blocks, all_block_ids:, frontmatter:)
    block_ids = all_block_ids ? :all : document.commented_block_ids
    markers = block_ids.present? ? {block_ids: block_ids} : {}
    markdown = BlocknoteConverterService.blocks_to_markdown(blocks, **markers)
    frontmatter ? document.to_frontmatter + markdown : markdown
  end

  identifier :id

  fields :title, :created_at, :updated_at

  field(:icon) { |document| document.icon&.as_json }
  field :color

  # What the React pages and the editor get: the title and its icon, plus the title as it is
  # typed into the editor (see HasIcon).
  view :react do
    field :title_for_editing
  end

  view :tagged do
    field :tags do |document|
      document.tags.map do |tag|
        "\##{tag.name}"
      end
    end
  end

  # What an update answers with: the document plus the sync_version of the content it left, for the
  # caller to send with its next update.
  view :updated do
    field :sync_version
  end

  # Content as BlockNote blocks.
  view :api do
    include_view :tagged

    field :content do |document|
      document.current_blocks
    end
  end

  # Which state of the content a read is of, and the sync_version to send back when updating it.
  # `source: :live` reads the live content instead of the latest saved version (a draft reads live
  # either way); `source` in the result says which one it was. The sync_version comes only with
  # live content: next to a saved version it would vouch for edits the client never saw.
  view :state do
    field :sync_version, exclude_if_nil: true do |document, options|
      document.sync_version if options[:source] == :live || document.draft?
    end

    field :source do |document, options|
      (options[:source] == :live || document.draft?) ? "live" : "saved_version"
    end
  end

  # What a v2 list shows of a document. The parent comes from the space's hierarchy, which the
  # caller reads once and passes in as `parents` ({document_id => parent_id}).
  view :summary do
    include_view :tagged

    field :space_id
    field(:parent_id) { |document, options| options[:parents]&.dig(document.id) }
  end

  # The v2 read of a document (see Api::V2::DocumentsController): the state it was read in, what
  # it is, the attachments its content points at and the content itself. `format: :blocks` gives
  # BlockNote blocks where the default gives Markdown; the other options are those of :mcp.
  view :v2 do
    include_view :summary
    include_view :state

    field :attachments do |_document, options|
      options[:attachments] || []
    end

    field :content do |document, options|
      blocks = options[:blocks] || document.blocks_from(options[:source])
      if options[:format] == :blocks
        {format: "blocks", body: blocks}
      else
        {format: "markdown", body: DocumentBlueprint.markdown_for(document, blocks, all_block_ids: options[:block_ids] != false, frontmatter: options[:frontmatter] == true)}
      end
    end
  end

  # Content as Markdown. Pass `frontmatter: true` to prefix it with a YAML frontmatter block, and
  # `block_ids: true` to end every block with its " ^id" marker (off here; the Read Document tool
  # turns it on). The blocks that have comments get theirs either way, so a client that sends the
  # document back does not lose the comments.
  #
  # `source: :live` reads the live content instead of the latest saved version (a draft reads live
  # either way); `source` in the result says which one it was. `sync_version` says which state of
  # the content it is, for a client to send back when it updates, so it comes only with live
  # content: next to a saved version it would vouch for edits the client never saw.
  view :mcp do
    include_view :tagged
    include_view :state

    # The attachments the document's content points at, when the caller works them out (the Read
    # Document tool does): a reader sees only the ones it may open.
    field :attachments, exclude_if_nil: true do |_document, options|
      options[:attachments]
    end

    field :content do |document, options|
      DocumentBlueprint.markdown_for(document, options[:blocks] || document.blocks_from(options[:source]),
        all_block_ids: options[:block_ids] == true, frontmatter: options[:frontmatter] == true)
    end
  end
end
