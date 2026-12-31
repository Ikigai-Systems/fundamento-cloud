module Api
  module V2
    # Spaces in the v2 contract (see the "REST API v2" plan in Fundamento).
    #
    # The document tree is opt-in (`include=documents`) because it can be large, and it has no
    # `npi` duplicate of the id. A space is renamed or has its access mode changed with PATCH, and
    # `archived: true|false` replaces v1's archive and unarchive routes. The icon is derived from
    # a leading emoji in the name, so there is nothing separate to set.
    class SpacesController < BaseController
      idempotent :create

      INCLUDES = %w[documents].freeze

      around_action :report_argument_errors, only: :update
      before_action :require_known_include, only: :show

      def index
        spaces = policy_scope(current_organization.spaces)
        spaces = (params[:archived] == "true") ? spaces.archived : spaces.without_archived
        page = paginate(spaces, order: [:name, :id])

        render json: {data: page.records.map { |space| SpaceBlueprint.render_as_hash(space) }, next_cursor: page.next_cursor} if stale_for?(page.records.map { |s| [s.id, s.updated_at] }, page.next_cursor, params[:archived])
      end

      def show
        space = find_space
        authorize_visible!(space)

        # The tree is made of documents, so a change to any of them (or to their order) must change the ETag.
        inputs = [space.id, space.updated_at, params[:include], (space.hierarchy.to_json if params[:include].present?)]
        render json: SpaceBlueprint.render_as_hash(space, view: view_for(params[:include])) if stale_for?(inputs)
      end

      def create
        space = current_organization.spaces.new(body_params(:name, :access_mode))
        authorize space, :create?
        space.save!

        render json: SpaceBlueprint.render_as_hash(space), status: :created
      end

      def update
        attrs = body_params(:name, :access_mode, :archived)
        space = find_space
        authorize_visible!(space)

        archived = archived_from(attrs)
        authorize space, :update? if attrs.key?(:name) || attrs.key?(:access_mode)
        # Asking for the state the space already has changes nothing, but still takes the right to
        # change it: so what is authorized is the move away from the current state.
        authorize space, (space.archived? ? :unarchive? : :archive?) unless archived.nil?

        space.assign_attributes(attrs.slice(:name, :access_mode))
        space.archived = archived unless archived.nil?
        space.save!

        render json: SpaceBlueprint.render_as_hash(space)
      end

      private

      def find_space
        current_organization.spaces.find(params[:id])
      end

      def view_for(include)
        (include == "documents") ? :v2_with_documents : :default
      end

      def require_known_include
        return if params[:include].blank? || INCLUDES.include?(params[:include])

        raise Problems::InvalidParameter.new(:include, "include must be one of #{INCLUDES.join(", ")}.")
      end

      # Only a real boolean: "false" or 0 would be read as true by a careless cast.
      def archived_from(attrs)
        return unless attrs.key?(:archived)
        return attrs[:archived] if [true, false].include?(attrs[:archived])

        raise ArgumentError, "archived must be true or false."
      end
    end
  end
end
