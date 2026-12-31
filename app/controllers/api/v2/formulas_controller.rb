module Api
  module V2
    # Evaluates a formula. A formula can run actions (it can change data), so this needs the write
    # scope and has a smaller budget than other writes.
    class FormulasController < BaseController
      self.rate_limits = {read: 1200, write: 60}

      def current_change_source = "formula"

      def eval
        attrs = body_params(:formula, :space_id)
        formula = attrs.require(:formula)

        space = nil
        if attrs[:space_id].present?
          space = current_organization.spaces.find_by_param!(attrs[:space_id])
          authorize_visible!(space)
        end

        result = FormulaService.evaluate(formula, space, current_organization_membership, additional_context: {})

        if result["error"]
          render_problem(:formula_error, 422, "Formula error", result["error"])
        else
          render json: result
        end
      end
    end
  end
end
