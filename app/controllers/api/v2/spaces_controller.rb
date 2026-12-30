module Api
  module V2
    class SpacesController < BaseController
      idempotent :create

      def index
        page = paginate(policy_scope(current_organization.spaces.without_archived), order: [:name, :id])

        render json: {data: page.records.map { |space| SpaceBlueprint.render_as_hash(space) }, next_cursor: page.next_cursor} if stale_for?(page.records.map { |s| [s.id, s.updated_at] }, page.next_cursor)
      end

      def create
        space = current_organization.spaces.new(body_params(:name, :access_mode))
        authorize space, :create?
        space.save!

        render json: SpaceBlueprint.render_as_hash(space), status: :created
      end
    end
  end
end
