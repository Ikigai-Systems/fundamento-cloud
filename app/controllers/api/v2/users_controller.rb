module Api
  module V2
    # The people of the organization: the lookup behind mentions and assignments. Only members of
    # the caller's organization are visible.
    class UsersController < BaseController
      def index
        users = current_organization.users
        users = users.where("users.first_name ILIKE :q OR users.last_name ILIKE :q OR users.email ILIKE :q OR CONCAT_WS(' ', users.first_name, users.last_name) ILIKE :q", q: "%#{User.sanitize_sql_like(params[:q].strip)}%") if params[:q].present?

        page = paginate(users, order: [:id])
        render json: {data: page.records.map { |user| UserBlueprint.render_as_hash(user, view: :api) }, next_cursor: page.next_cursor} if stale_for?(page.records.map { |u| [u.id, u.updated_at] }, page.next_cursor, params[:q])
      end

      def show
        user = current_organization.users.find(params[:id])
        render json: UserBlueprint.render_as_hash(user, view: :api) if stale_for?(user.id, user.updated_at)
      end
    end
  end
end
