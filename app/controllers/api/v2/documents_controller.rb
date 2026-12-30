module Api
  module V2
    # Documents in the v2 contract (see the "REST API v2" plan in Fundamento): the same reads and
    # the same stale-content guard as the MCP tools, over REST.
    #
    # A read is JSON (an envelope with the state it was read in, the attachments and the content)
    # or, as `.md` or `Accept: text/markdown`, the Markdown alone with the state in headers.
    # Content is live for someone who can edit the document and the saved version for anyone
    # else; only live content carries a sync_version, which an update must send back.
    class DocumentsController < BaseController
      idempotent :create

      SOURCES = %w[live saved_version].freeze
      CONTENT_FORMATS = %w[markdown blocks].freeze

      rescue_from DocumentService::StaleContent do |error|
        render_problem(:stale_content, 409, "Stale content", error.message, current_sync_version: error.sync_version)
      end
      rescue_from BlocknoteConverterService::ConversionError do
        render_problem(:conversion_failed, 422, "Conversion failed", "The Markdown could not be converted.")
      end
      rescue_from PandocConverterService::ConversionError do |error|
        render_problem(:conversion_failed, 422, "Conversion failed", error.message)
      end
      # The service refuses what it cannot make sense of (a blank title, nothing to change) with
      # an ArgumentError that says what is wrong.
      around_action :report_argument_errors, only: [:create, :update]

      before_action :accept_markdown, only: :show

      def index
        documents = policy_scope(current_organization.documents)
        documents = filter(documents)

        page = paginate(documents, order: [:title, :id])
        parents = parents_of(page.records)
        tags = page.records.map { |document| document.tags.map(&:name).sort }

        if stale_for?(page.records.map { |d| [d.id, d.updated_at, parents[d.id]] }, tags, page.next_cursor)
          render json: {data: page.records.map { |document| DocumentBlueprint.render_as_hash(document, view: :summary, parents: parents) }, next_cursor: page.next_cursor}
        end
      end

      def show
        document = current_organization.documents.find(params[:id])
        authorize_visible!(document)

        read = read_of(document)
        inputs = [document.id, document.updated_at, document.sync_version, document.versions.last&.then { |v| [v.id, v.updated_at] },
          document.tags.map(&:name).sort, read.source, read.content_format, read.block_ids, read.frontmatter, read.parent_id, read.attachments]
        return unless stale_for?(inputs)

        respond_to do |format|
          format.json { render json: envelope(document, read) }
          format.md do
            response.headers["Sync-Version"] = document.sync_version.to_s if read.live
            render body: DocumentBlueprint.markdown_for(document, read.blocks, all_block_ids: read.block_ids, frontmatter: read.frontmatter), content_type: "text/markdown"
          end
        end
      end

      def create
        attrs = body_params(:space_id, :parent_id, :title, :icon, :color, :markdown, :file)
        space = current_organization.spaces.find(attrs.require(:space_id))
        authorize_visible!(space)
        raise ArgumentError, "Either markdown or file must be present" if attrs[:markdown].nil? && attrs[:file].nil?

        service = DocumentService.new(pundit_user: pundit_user)
        document = if attrs[:file].present?
          service.create_from_file!(space_id: space.id, parent_document_id: attrs[:parent_id], title: attrs[:title], icon: attrs[:icon], color: attrs[:color], file: attrs[:file])
        else
          service.create!(space_id: space.id, parent_document_id: attrs[:parent_id], title: attrs[:title], icon: attrs[:icon], color: attrs[:color], markdown: attrs[:markdown])
        end

        response.headers["Location"] = api_v2_document_url(document)
        render json: envelope(document, read_of(document, source: "live")), status: :created
      end

      def update
        attrs = body_params(:markdown, :title, :icon, :color, :sync_version)
        document = current_organization.documents.find(params[:id])
        authorize_visible!(document)
        authorize document, :update?

        # A rename, icon or color change needs no token; replacing the content does, because what
        # is sent would otherwise overwrite edits the caller never saw.
        if !attrs[:markdown].nil? && attrs[:sync_version].nil?
          return render_problem(:sync_version_required, 422, "sync_version required", "Replacing the content needs the sync_version you read it at.", current_sync_version: document.sync_version)
        end

        document = DocumentService.new(pundit_user: pundit_user)
          .update!(document_id: document.id, markdown: attrs[:markdown], title: attrs[:title], icon: attrs[:icon], color: attrs[:color], sync_version: attrs[:sync_version])

        render json: envelope(document, read_of(document, source: "live"))
      end

      private

      # The API routes default to JSON, which hides the Accept header; a client that asks for
      # Markdown there (and gave no extension) gets it.
      def accept_markdown
        request.format = :md if params[:format].to_s == "json" && !request.path.end_with?(".json") && request.accepts.include?(Mime[:md])
      end

      # What a read of +document+ is: the content (blocks, in which source) and how it is shown.
      Read = Struct.new(:source, :live, :blocks, :attachments, :parent_id, :content_format, :block_ids, :frontmatter, keyword_init: true)

      def read_of(document, source: params[:source])
        raise Problems::InvalidParameter.new(:source, "source must be one of #{SOURCES.join(", ")}.") unless source.blank? || SOURCES.include?(source)

        content_format = params[:content_format].presence || "markdown"
        raise Problems::InvalidParameter.new(:content_format, "content_format must be one of #{CONTENT_FORMATS.join(", ")}.") unless CONTENT_FORMATS.include?(content_format)

        # Versions are what a reader sees, so only someone who can edit gets the live content.
        live = source != "saved_version" && Pundit.policy!(pundit_user, document).update?
        blocks = document.blocks_from(live ? :live : :saved)

        Read.new(
          source: live ? :live : :saved, live: live || document.draft?, blocks: blocks,
          attachments: DocumentAttachments.call(document: document, blocks: blocks, pundit_user: pundit_user),
          parent_id: document.space.parent_ids[document.id], content_format: content_format.to_sym,
          block_ids: params[:block_ids] != "false", frontmatter: params[:frontmatter] == "true"
        )
      end

      def envelope(document, read)
        DocumentBlueprint.render_as_hash(document, view: :v2, source: read.source, blocks: read.blocks, attachments: read.attachments,
          parents: {document.id => read.parent_id}, format: read.content_format, block_ids: read.block_ids, frontmatter: read.frontmatter)
      end

      # The documents of the page, each with its parent: one walk of the hierarchy per space.
      def parents_of(documents)
        Space.where(id: documents.map(&:space_id).uniq).map(&:parent_ids).reduce({}, :merge)
      end

      def parse_time(value)
        Time.iso8601(value.to_s)
      rescue ArgumentError
        raise Problems::InvalidParameter.new(:updated_since, "updated_since must be an ISO 8601 time.")
      end

      def report_argument_errors
        yield
      rescue ArgumentError => error
        render_problem(:invalid_request, 422, "Invalid request", error.message)
      end

      def filter(documents)
        if params[:space_id].present?
          space = current_organization.spaces.find(params[:space_id])
          authorize_visible!(space)
          documents = documents.where(space: space)
        end

        if params[:parent_id].present?
          parent = documents.find(params[:parent_id])
          documents = documents.where(id: parent.space.get_children_ids_from_hierarchy(parent.id))
        end

        tags = params[:tags].to_s.split(",").map { |tag| tag.strip.downcase.delete_prefix("#") }.reject(&:blank?).uniq
        documents = documents.where(id: ObjectTag.object_ids_tagged("Document", tags)) if tags.any?

        if params[:updated_since].present?
          documents = documents.where(updated_at: parse_time(params[:updated_since])..)
        end

        documents.includes(:tags)
      end
    end
  end
end
