# frozen_string_literal: true

# The catalog of the APIs this host serves (RFC 9727), so a client that has only the host can
# find where each API is described. It names the v2 REST API; the MCP endpoint is found through
# the OAuth metadata next to it.
class WellKnown::ApiCatalogController < ApplicationController
  skip_before_action :verify_authenticity_token
  skip_before_action :authenticate_user!

  def show
    base = request.base_url
    expires_in 1.hour, public: true

    render json: {
      linkset: [
        {
          anchor: "#{base}/api/v2",
          "service-desc": [{href: "#{base}/api/v2/openapi.json", type: "application/vnd.oai.openapi+json"}],
          "service-doc": [{href: Api::V2::BaseController::DOCUMENTATION_URL, type: "text/html"}],
        },
      ],
    }, content_type: "application/linkset+json"
  end
end
