class ApiTokensController < ApplicationController
  include EnsureOrganization
  
  after_action :verify_authorized, except: [:index]
  before_action :ensure_turbo_request, only: [:new, :create]

  def index
    @api_tokens = pundit_user.organization_membership.api_tokens
  end

  def new
    @api_token = pundit_user.organization_membership.api_tokens.new

    authorize @api_token, :create?
  end

  def create
    @api_token = pundit_user.organization_membership.api_tokens.new(api_token_params)
    @api_token.organization = current_organization
    @api_token.scopes = ApiToken.scopes_from(params.dig(:api_token, :scope))
    @api_token.expires_at = ApiToken.expires_at_for(params.dig(:api_token, :expires_in))

    authorize @api_token, :create?

    if @api_token.save
      @api_tokens = pundit_user.organization_membership.api_tokens

      respond_to do |format|
        format.turbo_stream
      end
    else
      render :new
    end
  end

  def destroy
    @api_token = pundit_user.organization_membership.api_tokens.find(params[:id])

    authorize @api_token, :destroy?

    @api_token.destroy!

    redirect_to api_tokens_path, notice: "API Token was removed."
  end

  protected

  def api_token_params
    params.require(:api_token).permit(:title)
  end

  def ensure_turbo_request
    redirect_to api_tokens_path unless turbo_frame_request?
  end
end