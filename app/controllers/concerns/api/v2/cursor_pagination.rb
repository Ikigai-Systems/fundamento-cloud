# Keyset pagination for v2 lists: {data: [...], next_cursor: "..."}.
#
# A cursor is a signed, expiring copy of the sort key of the last record returned, so it
# stays valid while records are added or removed (unlike an offset), and a client can't
# forge one. Clients treat it as opaque.
#
#   page = paginate(scope, order: [:title, :id])
#   render json: {data: page.records.map { ... }, next_cursor: page.next_cursor}
module Api
  module V2
    module CursorPagination
      extend ActiveSupport::Concern

      DEFAULT_LIMIT = 50
      MAX_LIMIT = 100
      CURSOR_TTL = 1.day

      Page = Struct.new(:records, :next_cursor)

      private

      # +order+ is ascending and must end in a unique column (normally :id), so the sort key
      # of two records is never equal.
      def paginate(scope, order: [:id])
        table = scope.klass.arel_table
        columns = order.map(&:to_s)
        scope = scope.reorder(*order)

        if (values = decode_cursor(params[:cursor], columns.size))
          placeholders = columns.map { "?" }.join(", ")
          names = columns.map { |column| %("#{scope.klass.table_name}"."#{column}") }.join(", ")
          scope = scope.where("(#{names}) > (#{placeholders})", *values)
        end

        records = scope.limit(page_limit + 1).to_a
        next_cursor = encode_cursor(records[page_limit - 1], columns) if records.size > page_limit
        Page.new(records.first(page_limit), next_cursor)
      end

      def page_limit
        requested = params[:limit].presence
        return DEFAULT_LIMIT unless requested

        Integer(requested, exception: false)&.clamp(1, MAX_LIMIT) || raise(Problems::InvalidLimit)
      end

      def encode_cursor(record, columns)
        values = columns.map { |column| record.public_send(column).then { |value| value.respond_to?(:iso8601) ? value.iso8601(6) : value } }
        cursor_verifier.generate(values, expires_in: CURSOR_TTL)
      end

      def decode_cursor(cursor, size)
        return if cursor.blank?

        values = cursor_verifier.verified(cursor)
        raise Problems::InvalidCursor unless values.is_a?(Array) && values.size == size

        values
      end

      def cursor_verifier
        Rails.application.message_verifier(:api_v2_cursor)
      end
    end
  end
end
