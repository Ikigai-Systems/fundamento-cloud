class Tables::ColumnsController < ApplicationController
  include EnsureOrganization

  before_action :load_table

  def index
    render json: @table.columns_in_order.as_json(only: %i[id name kind formula configuration options previous_column_id created_at updated_at])
  end

  protected

  def load_table
    @table = self.current_organization.tables.find(params[:table_id])
  end
end