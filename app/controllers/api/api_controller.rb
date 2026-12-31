module Api
  class ApiController < ActionController::Base
    include Pundit::Authorization
    include ActiveStorage::SetCurrent

    # Token clients send no CSRF token, so a write without one runs with an empty session
    # instead of being rejected. A browser session then can't authenticate it; only the
    # Authorization header can. Must run before authenticate_user_from_headers!.
    protect_from_forgery with: :null_session

    before_action :authenticate_user_from_headers!
    before_action :require_token_scope!
    before_action :set_current_attributes

    rescue_from Pundit::NotAuthorizedError do |_exception|
      head :forbidden
    end

    protected

    # Attributes table change events are recorded against. Subclasses override
    # #current_change_source to name a more specific origin.
    def set_current_attributes
      Current.user = current_user
      Current.change_source = current_change_source
    end

    def current_change_source = "api"

    def authenticate_user_from_headers!
      return if authenticate_with_doorkeeper_token

      # Warden hands back a user it finds in the session without running the strategy, so a
      # browser session alone must not count: only the strategy sets the token's scopes.
      if request.env["warden"].authenticate(:api_token, scope: :user) && request.env["api_token.scopes"]
        @token_scopes = request.env["api_token.scopes"]
      else
        response.headers["WWW-Authenticate"] = %(Bearer resource_metadata="#{protected_resource_metadata_url}")
        head :unauthorized
      end
    end

    # The scopes the credential was granted (see ApiToken::SCOPES). Set by whichever strategy
    # authenticated; ApiToken.covers? knows what they imply.
    def token_scopes
      @token_scopes || []
    end

    # The scope this request needs. An endpoint that reads over POST (a search with a body,
    # a formula) overrides it.
    def required_scope
      (request.get? || request.head?) ? ApiToken::READ : ApiToken::WRITE
    end

    def require_token_scope!
      insufficient_scope!(required_scope) unless ApiToken.covers?(token_scopes, required_scope)
    end

    def insufficient_scope!(scope)
      response.headers["WWW-Authenticate"] = %(Bearer error="insufficient_scope", scope="#{scope}", resource_metadata="#{protected_resource_metadata_url}")
      head :forbidden
    end

    # RFC 9728 metadata describing this resource; MCP clients start OAuth discovery from it.
    def protected_resource_metadata_url
      "#{request.base_url}/.well-known/oauth-protected-resource"
    end

    def authenticate_with_doorkeeper_token
      token_string = request.headers["Authorization"]
      return false unless token_string&.start_with?("Bearer ")

      token_string = token_string[7..]
      oauth_token = Doorkeeper::AccessToken.by_token(token_string)
      return false unless oauth_token&.accessible?

      membership_id = oauth_token.organization_membership_id
      return false if membership_id.blank?

      membership = OrganizationMembership.find_by(id: membership_id)
      return false unless membership && membership.user_id == oauth_token.resource_owner_id
      # A trashed organization keeps its tokens, so untrashing it needs no reconnecting.
      return false if membership.organization.trashed?

      oauth_token.update_column(:used_at, Time.current)

      @token_scopes = ApiToken.scopes_from_oauth(oauth_token.scopes.to_a)

      Current.organization = membership.organization

      # For this request only: a bearer token authenticates every request on its own.
      sign_in(membership.user, scope: :user, store: false)
      true
    end

    def authenticate_user_from_api_token!
      request.env["warden"].authenticate!(:api_token, scope: :user)
    end

    def current_organization
      Current.organization
    end

    def pundit_user
      PolicyUserContext.new(current_user, current_organization)
    end

    # TODO: In the future implement this as devise scope, the same way we handle Superintendents
    def current_organization_membership
      pundit_user&.organization_membership
    end
  end
end