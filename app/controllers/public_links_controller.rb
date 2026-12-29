class PublicLinksController < ApplicationController
  include EnsureOrganization

  JSON_FIELDS = %i[id object_id object_type allowed_emails created_at updated_at].freeze

  after_action :verify_authorized

  def new
    @public_link = current_organization.public_links.new(create_params)

    authorize @public_link.object.space, :show?

    respond_to do |format|
      format.html { redirect_to public_links_path }
      format.json { render json: @public_link.as_json(only: JSON_FIELDS) }
      format.turbo_stream
    end
  end

  def create
    @public_link = current_organization.public_links.new(create_params)
    @public_link.updated_by = current_user

    authorize @public_link.object.space, :update?

    if @public_link.save
      respond_to do |format|
        format.html { redirect_to @public_link }
        format.json { render json: @public_link.as_json(only: JSON_FIELDS), status: :created }
        format.turbo_stream
      end
    else
      render json: @public_link.errors, status: :unprocessable_content
    end
  end

  def update
    @public_link = current_organization.public_links.find(params[:id])
    @public_link.generate_id if params[:refresh].to_b
    @public_link.updated_by = current_user

    authorize @public_link.object.space, :update?

    if @public_link.save
      respond_to do |format|
        format.html { redirect_to @public_link }
        format.json { render json: @public_link.as_json(only: JSON_FIELDS) }
        format.turbo_stream
      end
    else
      render json: @public_link.errors, status: :unprocessable_content
    end
  end

  def destroy
    @public_link = current_organization.public_links.find(params[:id])

    authorize @public_link.object.space, :update?

    @public_link.destroy!

    respond_to do |format|
      format.html { redirect_to public_links_path }
      format.json { render json: @public_link.as_json(only: JSON_FIELDS) }
      format.turbo_stream
    end
  end

  def show
    @public_link = current_organization.public_links.find(params[:id])
    # @public_link.increment!(:clicks)

    authorize @public_link.object.space, :show?

    respond_to do |format|
      format.html { redirect_to public_links_path }
      format.json { render json: @public_link.as_json(only: JSON_FIELDS) }
      format.turbo_stream
    end
  end

  def index
    @public_links = current_organization.public_links

    authorize current_organization, :show?

    respond_to do |format|
      format.html
      format.json { render json: @public_links.as_json(only: JSON_FIELDS) }
    end
  end

  protected

  def create_params
    params.require(:public_link).permit(:object_id, :object_type)
  end

end