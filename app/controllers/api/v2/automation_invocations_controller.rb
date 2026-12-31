module Api
  module V2
    # Runs of a webhook automation. The body of the request is the webhook payload, forwarded as it
    # is to the automation's formula, so unlike other v2 writes it is not a flat set of fields.
    #
    # Invoking answers 202: the formula runs in the background. Poll the invocation (or use the
    # Location header) for its state. A webhook sender that retries should send an Idempotency-Key,
    # so one delivery doesn't run twice.
    #
    # The run is the caller's: they must be able to edit the automation.
    class AutomationInvocationsController < BaseController
      idempotent :create

      rescue_from ActionDispatch::Http::Parameters::ParseError do
        render_problem(:invalid_body, 400, "Invalid body", "The request body could not be parsed as its Content-Type says.")
      end

      def create
        automation = find_automation
        authorize automation, :update?

        unless automation.webhook?
          return render_problem(:automation_not_invocable, 422, "Not invocable", "Only webhook automations can be invoked over the API.")
        end

        # What was received is logged without its content: a payload can hold anything.
        logger.info("Received webhook automation request (#{request.content_type}, #{request.raw_post.bytesize} bytes)") if automation.debug_at.present?

        invocation = automation.invocations.create!(
          organization_id: automation.organization_id, space_id: automation.space_id, run_as: current_organization_membership,
          kind: automation.kind, formula: automation.formula, webhook: request.raw_post
        )
        AutomationInvocationJob.perform_later(invocation)

        response.headers["Location"] = api_v2_automation_invocation_url(automation, invocation)
        render json: AutomationInvocationBlueprint.render_as_hash(invocation), status: :accepted
      end

      def show
        automation = find_automation
        invocation = automation.invocations.find(params[:id])

        render json: AutomationInvocationBlueprint.render_as_hash(invocation)
      end

      private

      def find_automation
        automation = current_organization.automations.find(params[:automation_id])
        authorize_visible!(automation)
        automation
      end
    end
  end
end
