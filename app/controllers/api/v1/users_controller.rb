class Api::V1::UsersController < Api::ApiController
  include Api::V1::Deprecated
  def show
    @user = User.find(params[:id])

    pundit_user = PolicyUserContext.new(current_organization_membership.user, current_organization_membership.organization)

    Pundit.authorize(pundit_user, @user, :show?)

    render json: UserBlueprint.render(@user, view: :api)
  rescue Pundit::NotAuthorizedError, ActiveRecord::RecordNotFound => e
    render json: "'#{params[:id]}' is invalid user reference", status: :not_found
  end
end