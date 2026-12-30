class Tables::TablesController < ApplicationController
  include EnsureOrganization
  include LoadTable.from_param(:id)
  include TrackObjectVisit.for_instance_variable(:@table)

  after_action :verify_authorized_or_index_scoped

  before_action :load_space, only: [:new, :create]
  before_action :load_table, except: [:new, :create, :index]

  def index
    @tables = policy_scope(current_organization.tables.lexicographically)

    space_id = params[:space_id]

    @tables = @tables.where(space: current_organization.spaces.find_by_param!(space_id)) if space_id.present?

    query = params[:query]
    @tables = @tables.where.like(name: "%#{query}%") if query.present?

    @tables = @tables.select(:id, :name, *HasIcon::COLUMNS, *HasColor::COLUMNS) if params[:mention].to_b

    respond_to do |format|
      format.json do
        if params[:mention].to_b
          render json: @tables, only: [:id, :name, *HasIcon::COLUMNS, *HasColor::COLUMNS]
        else
          render json: TableBlueprint.render(@tables, view: :react)
        end
      end
      format.all { head :unprocessable_content }
    end
  end

  def sidebar
    authorize @table, :show?

    if params[:tab] == "details"
      render template: "tables/_sidebar/details"
    elsif params[:tab] == "visitors"
      render Object::SidebarVisitorsTab.new(object: @table)
    elsif params[:tab] == "connections"
      render Object::SidebarConnectionsTab.new(object: @table, pundit_user: pundit_user)
    else
      render "tables/sidebar"
    end
  end

  def new
    @table = @space.tables.new

    authorize @table, :create?

    render "tables/new"
  end

  def create
    # Create ignores color on purpose: it is set through update, which routes it through assign_color.
    create_params = table_params.except(:csv_file, :color)
    if create_params[:name].nil?
      create_params[:name] = "Table " + Nanoid.generate(size: 4)
    end
    @table = @space.tables.new(create_params)

    authorize @table, :create?

    @table.organization = @space.organization

    if @table.save
      uploaded_file = params[:table].fetch(:csv_file, nil)
      if uploaded_file.present?
        begin
          @table.import_from_csv(uploaded_file)
        rescue CSV::InvalidEncodingError
          @table.import_from_csv(uploaded_file, "iso-8859-1")
        end
      else
        last_column = nil
        params.dig(:table, :columns)&.each do |column|
          last_column = @table.columns.create!(
            previous_column: last_column,
            organization_id: @table.organization_id,
            id: column["id"],
            name: column["name"],
            kind: Tables::Column::to_kind(column["type"])
          )
        end
        last_row = nil
        params.dig(:table, :rows)&.each do |row|
          last_row = @table.rows.create!(
            previous_row: last_row,
            organization_id: @table.organization_id,
            id: row["id"]
          )
          @table.columns.each do |column|
            last_row.cells.create!(
              table: @table,
              column: column,
              organization_id: @table.organization_id,
              )
          end
        end
      end

      respond_to do |format|
        format.json { render json: TableBlueprint.render(@table, view: :react) }
        format.html { redirect_to edit_table_path(@table), notice: "Table created" }
      end
    else
      respond_to do |format|
        format.json { render json: TableBlueprint.render(@table, view: :react), status: :unprocessable_content }
        format.html { render "tables/new" }
      end
    end
  rescue ActiveRecord::RecordNotUnique => e
    @table.errors.add(:name, "must be unique within Space")
    respond_to do |format|
      format.json { render json: TableBlueprint.render(@table, view: :react), status: :unprocessable_content }
      format.html { render "tables/new" }
    end
  rescue Table::TooLarge => e
    # The import rolled back, so the table is empty; keeping it would leave a stray.
    @table.destroy if @table.persisted?
    @table.errors.add(:base, e.message)
    respond_to do |format|
      format.json { render json: TableBlueprint.render(@table, view: :react), status: :unprocessable_content }
      format.html { render "tables/new" }
    end
  end

  def show
    authorize @table, :show?

    respond_to do |format|
      # ad json format: as an exception, frontend won't use camelCase -> snake_case deserialization of response payload from this endpoint
      format.json do
        render json: {
          table: TableBlueprint.render_as_hash(@table, view: :react),
          data: TableDataBlueprint.render(@table.data_to_json(evaluate_formulas: true, evaluate_as: current_organization_membership))
        }
      end

      format.html do
        @tables = @space.tables.lexicographically

        render "tables/show", layout: content_layout
      end
    end
  end

  def edit
    authorize @table, :update?

    @tables = @space.tables.lexicographically

    render "tables/edit", layout: content_layout
  end

  def update
    authorize @table, :update?

    begin
      @table.assign_color(table_params[:color])
    rescue ArgumentError => e
      return render json: { errors: { base: e.message } }, status: :unprocessable_content
    end

    @table.update!(table_params.except(:color))

    if table_params[:archived].present?
      if table_params[:archived] == "true"
        redirect_to space_path(@table.space), notice: 'Table has been archived.'
      else
        redirect_to edit_table_path(@table), notice: 'Table has been restored.'
      end
      return
    end

    respond_to do |format|
      format.json { render json: TableBlueprint.render(@table, view: :react) }
      format.html { render action: 'edit' }
    end
  rescue ActiveRecord::RecordNotUnique => e
    @table.errors.add(:name, "must be unique within Space")
    respond_to do |format|
      format.json { render json: {errors: @table.errors}, status: :unprocessable_content }
      format.html { render action: 'edit' }
    end
  end

  def destroy
    authorize @table, :destroy?

    @table.trash!(by: current_user)

    redirect_to space_path(@space),
      notice: "Table has been deleted. It can be restored for the next #{Trashable::RETENTION.inspect}."
  end

  def update_by_rowstack
    # note: as an exception, frontend doesn't use camelCase -> snake_case serialization of request payload before sending it to this endpoint
    authorize @table, :update?

    event = params[:event]
    event_type = event["type"]

    case event_type
    when "update_row"
      row = @table.rows.find(event["rowId"])

      @table.transaction do
        event["update"].each do |column_id, new_cell_value|
          @table.columns.find(column_id).cells.find_by(row_id: row).update(value: new_cell_value)
        end
      end
    when "update_rows"
      @table.transaction do
        event["rows"].each do |event_row|
          row = @table.rows.find(event_row["rowId"])
          event_row["update"].each do |column_id, new_cell_value|
            @table.columns.find(column_id).cells.find_by(row_id: row).update(value: new_cell_value)
          end
        end
      end
    when "add_row"
      row_id = event["rowId"]
      @table.add_row(row_id)
    when "delete_rows"
      @table.transaction do
        event["rows"][0].each do |row_id|
          row = @table.rows.find(row_id)
          next_row = row.next_row
          next_row.update(previous_row: row.previous_row) unless next_row.nil?
          row.destroy
        end
      end
    when "add_column"
      @table.ensure_room_for_columns!(1)

      update = event["update"]

      @table.transaction do
        last_column = @table.columns_in_order.last # todo: handle "position" in event payload
        new_column = @table.columns.create!(
          previous_column: last_column,
          organization_id: @table.organization_id,
          id: event["colId"],
          name: update["name"],
          kind: Tables::Column::to_kind(update["type"])
        )
        @table.rows.each do |row|
          new_column.cells.create!(
            table: @table,
            row: row,
            # value: value, # todo: maybe in event["update"]["data"] there is prefilled value, handle that
            organization_id: @table.organization_id,
          )
        end
      end
    when "update_column"
      column = @table.columns.find(event["colId"])
      update = event["update"]

      column.name = update["name"] if update.has_key?("name")
      column.kind = Tables::Column::to_kind(update["type"]) if update.has_key?("type")
      column.options = update["options"] if update.has_key?("options")
      column.formula = update["fundamentoFormula"] if update.has_key?("fundamentoFormula")
      column.configuration = update["configuration"] if update.has_key?("configuration")
      column.save! if column.changed?
    when "delete_column"
      @table.transaction do
        column = @table.columns.find(event["colId"])
        next_column = column.next_column
        next_column.update(previous_column: column.previous_column) unless next_column.nil?
        column.destroy
      end
    else
      raise "Unrecognized rowstack update event type: #{event_type}"
    end

    respond_to do |format|
      format.json { render json: {} }
      format.all { head :unprocessable_content }
    end
  rescue Table::TooLarge => e
    respond_to do |format|
      format.json { render json: { error: e.message }, status: :unprocessable_content }
      format.all { head :unprocessable_content }
    end
  end

  def preview_formula
    authorize @table, :show?

    row = @table.rows.find(params["row_id"])
    formula = params["formula"]

    # The same typed values a formula column sees, so a date column needs no ToDate here either.
    time_zone = @table.organization.time_zone
    columns = @table.columns_in_order
    values_by_column_id = row.cells.to_h { |cell| [cell.column_id, cell.value] }
    current_row = Tables::FormulaRow.new(columns, values_by_column_id, time_zone) do |column_formula, formula_row|
      FormulaService.evaluate(column_formula, @table.space, current_organization_membership, additional_context: { "currentRow" => formula_row })
    end

    formula_evaluation = FormulaService.evaluate(
      formula,
      @table.space,
      current_organization_membership,
      additional_context: { "currentRow" => current_row }
    )

    # Shown as the text the formula column would hold, in the format of the column being edited
    # (ISO dates when the column is not given or not found).
    unless formula_evaluation.key?("error")
      target = columns.find { |column| column.id == params["col_id"] } || Tables::Column.new
      formula_evaluation = formula_evaluation.merge("result" => Tables::FormulaValues.serialized(target, formula_evaluation["result"], time_zone))
    end

    respond_to do |format|
      format.json { render json: formula_evaluation }
      format.all { head :unprocessable_content }
    end
  end

  def move_column_left
    authorize @table, :update?

    column = @table.columns.find(params["col_id"])

    column.move_left
  end

  def move_column_right
    authorize @table, :update?

    column = @table.columns.find(params["col_id"])

    column.move_right
  end

  private

  def table_params
    params.require(:table).permit(:name, :color, :archived, :csv_file)
  end

  def load_space
    @space = current_organization.spaces.find_by_param!(params[:space_id] || params.dig(:table, :space_id))
  end

  def subtitle
    instance_variable_defined?(:@table) && @table.name
  end
end