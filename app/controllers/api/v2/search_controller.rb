module Api
  module V2
    # Search in the v2 contract: the same filters and ranking as the MCP search and v1, with the
    # shared list envelope.
    #
    # Results are ranked (best title match first), so they can't be paged by a key the way the
    # other lists are; the cursor is a signed offset instead. A page can therefore shift when
    # objects change between requests, which is why a search is not cached.
    class SearchController < BaseController
      around_action :report_argument_errors

      # Looking in a space the caller cannot see is the same as looking in one that does not exist.
      rescue_from Pundit::NotAuthorizedError do
        render_problem(:not_found, 404, "Not found", "No such object, or you cannot see it.")
      end

      def show
        limit = page_limit
        offset = offset_from_cursor
        result = ObjectSearch.call(pundit_user:, limit:, offset:, **filters)

        next_offset = offset + limit
        next_cursor = cursor_verifier.generate(next_offset, expires_in: CursorPagination::CURSOR_TTL) if next_offset < result[:total]

        render json: {data: result[:objects], next_cursor: next_cursor}
      end

      private

      def filters
        {
          query: params[:query],
          space_id: params[:space_id],
          updated_after: params[:updated_after],
          updated_before: params[:updated_before],
          object_types: list(params[:object_types]),
          tags: list(params[:tags]),
        }
      end

      def list(value) = value.to_s.split(",").map(&:strip).reject(&:blank?)

      def offset_from_cursor
        return 0 if params[:cursor].blank?

        offset = cursor_verifier.verified(params[:cursor])
        raise Problems::InvalidCursor unless offset.is_a?(Integer) && offset >= 0

        offset
      end
    end
  end
end
