# API v1 still works as it always did, but v2 replaces it. Every v1 response says so with the
# standard headers, so a client or a gateway can notice before the sunset date:
#
# * Deprecation (RFC 9745): since when v1 is deprecated.
# * Sunset (RFC 8594): when it may stop working. Nothing is switched off on that date by itself.
# * Link: where the replacement is described.
#
# The webhook automation URL (Api::V1::AutomationInvocationsController) is deliberately left out:
# those URLs are pasted into other systems and never go away.
module Api
  module V1
    module Deprecated
      extend ActiveSupport::Concern

      DEPRECATED_AT = Time.utc(2026, 12, 31)
      SUNSET_AT = Time.utc(2027, 12, 31)
      DOCUMENTATION_URL = "https://docs.fundamento.it/guide/api".freeze

      included do
        # First, so that a 401 or a 403 carries them too.
        prepend_before_action :set_deprecation_headers
      end

      private

      def set_deprecation_headers
        response.set_header("Deprecation", "@#{DEPRECATED_AT.to_i}")
        response.set_header("Sunset", SUNSET_AT.httpdate)
        response.set_header("Link", %(<#{DOCUMENTATION_URL}>; rel="deprecation"; type="text/html", </api/v2/openapi.json>; rel="successor-version"))
      end
    end
  end
end
