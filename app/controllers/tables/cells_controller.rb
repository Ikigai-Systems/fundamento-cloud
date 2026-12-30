class Tables::CellsController < ApplicationController
  include EnsureOrganization

  before_action :load_table_row

  def index
    render json: @row.cells.as_json(only: %i[id column_id row_id table_id value created_at updated_at])
  end

  def update
    @cell = @row.cells.find(params[:id])

    if @cell.update(update_params)
      render json: @cell.as_json(only: %i[id value created_at updated_at]), status: :ok
    else
      render json: @cell.errors, status: :unprocessable_content
    end
  end

  protected

  def load_table_row
    @row = self.current_organization.tables.find(params[:table_id]).rows.find(params[:row_id])
  end

  def update_params
    params.require(:cell).permit(:value)
  end
end