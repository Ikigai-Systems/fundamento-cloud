module Api
  module V2
    # Tables in the v2 contract. A table is found by id (a name is a filter on the list, never an
    # id), its rows are a separate paged resource, and the formulas in them are evaluated unless
    # asked otherwise.
    class TablesController < BaseController
      around_action :report_argument_errors, only: :update

      def index
        tables = policy_scope(current_organization.tables).without_archived
        tables = tables.where(name: params[:name]) if params[:name].present?
        if params[:space_id].present?
          space = current_organization.spaces.find(params[:space_id])
          authorize_visible!(space)
          tables = tables.where(space: space)
        end

        page = paginate(tables, order: [:name, :id])
        render json: {data: page.records.map { |table| TableBlueprint.render_as_hash(table) }, next_cursor: page.next_cursor} if stale_for?(page.records.map { |t| [t.id, t.updated_at] }, page.next_cursor, params[:name], params[:space_id])
      end

      def show
        table = find_table
        render json: TableBlueprint.render_as_hash(table, view: :v2) if stale_for?(table.id, table.updated_at, table.columns.maximum(:updated_at))
      end

      # Name, icon and color; a blank icon or color removes it.
      def update
        attrs = body_params(:name, :icon, :color)
        table = find_table
        authorize table, :update?
        raise ArgumentError, "Provide a name, icon, color, or any mix." if attrs.values_at(:name, :icon, :color).all?(&:nil?)

        table.assign_title_and_icon(title: attrs[:name], icon: attrs[:icon])
        table.assign_color(attrs[:color])
        table.save!

        render json: TableBlueprint.render_as_hash(table, view: :v2)
      end

      # The rows, keyed by column id (each also carries its own "id"). Formula columns are
      # evaluated unless evaluate=false asks for the stored values. The cursor is an offset.
      def rows
        table = find_table
        limit = page_limit
        offset = offset_from_cursor

        data = table.data_to_json(evaluate_formulas: params[:evaluate] != "false", evaluate_as: current_organization_membership)
        render json: {data: data[:rows].slice(offset, limit) || [], next_cursor: next_offset_cursor(offset + limit, data[:rows].size)}
      end

      private

      def find_table
        table = current_organization.tables.find(params[:id] || params[:table_id])
        authorize_visible!(table)
        table
      end
    end
  end
end
