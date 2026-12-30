module Api
  module V2
    # Who the token acts as: lets a client (or an agent) check its own access.
    class MeController < BaseController
      def show
        membership = current_organization_membership

        render json: {
          user: UserBlueprint.render_as_hash(current_user, view: :api),
          organization: {id: current_organization.id, name: current_organization.name},
          role: membership&.role,
          auth: @auth_kind,
          scopes: ApiToken.expand(token_scopes)
        }
      end
    end
  end
end
