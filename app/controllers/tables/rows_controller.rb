class Tables::RowsController < ApplicationController
  include EnsureOrganization

  before_action :load_table

  def index
    render json: @table.rows_in_order.as_json(only: %i[id previous_row_id created_at updated_at])
  end

  protected

  def load_table
    @table = self.current_organization.tables.find(params[:table_id])
  end
end