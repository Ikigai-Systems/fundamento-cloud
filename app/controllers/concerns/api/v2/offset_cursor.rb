# Cursors for v2 lists that can't be paged by a key (ranked search results, the rows of a table,
# which are a linked list): a signed, expiring offset. Clients treat it as opaque. A page can shift
# if objects change between requests, which is why such lists are not cached.
#
#   offset = offset_from_cursor
#   render json: {data: rows.slice(offset, limit), next_cursor: next_offset_cursor(offset + limit, total)}
module Api
  module V2
    module OffsetCursor
      extend ActiveSupport::Concern

      private

      def offset_from_cursor
        return 0 if params[:cursor].blank?

        offset = cursor_verifier.verified(params[:cursor])
        raise Problems::InvalidCursor unless offset.is_a?(Integer) && offset >= 0

        offset
      end

      def next_offset_cursor(next_offset, total)
        cursor_verifier.generate(next_offset, expires_in: CursorPagination::CURSOR_TTL) if next_offset < total
      end
    end
  end
end
