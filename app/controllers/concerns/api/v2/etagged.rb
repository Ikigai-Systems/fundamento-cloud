# Cache validation for v2 reads.
#
# The ETag is opaque and weak. A representation depends on more than the content: who is
# asking (an editor reads the live draft, a viewer the saved version), the format and the
# options asked for, and metadata such as the title. Callers pass every input that changes
# what they render; the reader, the organization and the Accept header are added here.
#
# Clients must never parse it. Adding an input, or bumping VERSION to invalidate every
# cached copy, is therefore not a breaking change.
#
# This is not the write guard: replacing content is protected by sync_version in the body.
module Api
  module V2
    module Etagged
      extend ActiveSupport::Concern

      VERSION = 1

      private

      # Sets the validators and answers 304 when the client's copy is current. Returns true
      # when the caller still has to render the body:
      #
      #   render json: ... if stale_for?(document.sync_version, document.title, source)
      def stale_for?(*inputs)
        reader = [current_user&.id, current_organization&.id, request.headers["Accept"]]
        stale = stale?(weak_etag: etag_inputs([VERSION, reader, *inputs]))
        response.headers["Vary"] = "Authorization, Accept"
        # Rails rebuilds the header from this hash when the response is committed, so setting
        # the header itself would be overwritten.
        response.cache_control.merge!(no_cache: true, extras: ["private"])
        stale
      end

      # Times are written to the second by default, so two edits within one second would
      # share an ETag. Keep the microseconds.
      def etag_inputs(value)
        case value
        when Array then value.map { |element| etag_inputs(element) }
        when Time, ActiveSupport::TimeWithZone, DateTime then value.utc.iso8601(6)
        else value
        end
      end
    end
  end
end
