# Base of the v2 REST API (see the "REST API v2" plan in Fundamento).
#
# Same authentication as v1 (an API token or an OAuth token for one organization), with
# the v2 conventions on top: problem+json errors, signed cursors for lists, flat request
# bodies that reject unknown fields, opaque ETags, and a request id on every response.
module Api
  module V2
    class BaseController < Api::ApiController
      include Problems
      include CursorPagination
      include OffsetCursor
      include Etagged
      include Idempotent
      include RateLimited

      # Where the machine-readable description and the guide of the API are (RFC 8631), so a
      # client that made one call can find the OpenAPI file from it.
      DOCUMENTATION_URL = "https://docs.fundamento.it/guide/api".freeze

      # v2 bodies are flat ({title: ...}), never wrapped in a key named after the controller.
      wrap_parameters false

      before_action :set_request_id_header
      # Before everything else, so a 401, 403 or 429 carries it as well.
      prepend_before_action :advertise_description

      protected

      # The fields of a JSON body (or form), restricted to +permitted+. A field outside the
      # list is a 422 naming it, so a typo such as sync_verison fails instead of being ignored.
      def body_params(*permitted)
        unknown = request.request_parameters.keys.map(&:to_s) - permitted.map { |key| key.is_a?(Hash) ? key.keys : key }.flatten.map(&:to_s)
        raise Problems::UnknownFields.new(unknown.sort) if unknown.any?

        params.permit(*permitted)
      end

      # An object the caller may not even see is a 404, so its existence is not revealed
      # (a 403 is only for something visible but not allowed: the policy raises it as usual).
      def authorize_visible!(record)
        authorize record, :show?
      rescue Pundit::NotAuthorizedError
        raise ActiveRecord::RecordNotFound
      end

      def authenticate_user_from_headers!
        return if authenticate_with_doorkeeper_token && (@auth_kind = :oauth)
        # Warden hands back a user it finds in the session without running the strategy, so a
        # browser session alone must not count: only the strategy sets the token's scopes.
        if request.env["warden"].authenticate(:api_token, scope: :user) && request.env["api_token.scopes"]
          @auth_kind = :api_token
          @token_scopes = request.env["api_token.scopes"]
          return
        end

        render_problem(
          :invalid_token, 401, "Authentication required", "Send a valid API token or OAuth access token as a Bearer token.",
          headers: {"WWW-Authenticate" => %(Bearer error="invalid_token", resource_metadata="#{protected_resource_metadata_url}")}
        )
      end

      private

      def set_request_id_header
        response.headers["X-Request-Id"] = request.request_id
      end

      def advertise_description
        links = [response.headers["Link"].presence, %(</api/v2/openapi.json>; rel="service-desc"; type="application/vnd.oai.openapi+json"), %(<#{DOCUMENTATION_URL}>; rel="service-doc"; type="text/html")]
        response.headers["Link"] = links.compact.join(", ")
      end
    end
  end
end
