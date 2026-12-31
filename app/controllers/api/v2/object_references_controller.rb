module Api
  module V2
    # What a document links to (mentions of documents, tables and people), as of its current content.
    class ObjectReferencesController < BaseController
      def index
        document = current_organization.documents.find(params[:document_id])
        authorize_visible!(document)

        page = paginate(ObjectReference.for_source(document).current, order: [:id])
        data = page.records.map { |ref| {node_id: ref.source_node_id, target_type: ref.target_type, target_id: ref.target_id, title: ref.title} }

        render json: {data: data, next_cursor: page.next_cursor} if stale_for?(data, page.next_cursor)
      end
    end
  end
end
