class ApiTokensController < ApplicationController
  include EnsureOrganization
  
  # What the form offers. A value it does not know falls back to the default instead of failing.
  ACCESS_SCOPES = {"read_write" => %w[read write], "read" => %w[read]}.freeze
  EXPIRIES = {"30" => 30.days, "90" => 90.days, "365" => 1.year, "never" => nil}.freeze
  DEFAULT_EXPIRY = 1.year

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
    @api_token.scopes = ACCESS_SCOPES.fetch(params.dig(:api_token, :access), ApiToken::SCOPES)
    @api_token.expires_at = EXPIRIES.fetch(params.dig(:api_token, :expires_in), DEFAULT_EXPIRY)&.from_now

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