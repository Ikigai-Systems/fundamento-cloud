# Errors of the v2 API, as RFC 9457 problem details (application/problem+json).
#
# Every failure has a stable +type+ (a URI clients can switch on), a +status+, a human
# +title+ and +detail+, and the +request_id+ to quote when asking for help. Extra members
# (current_sync_version, fields, errors) go in as keyword arguments.
module Api
  module V2
    module Problems
      extend ActiveSupport::Concern

      TYPE_BASE = "https://docs.fundamento.it/api/v2/problems".freeze

      # Raised by #body_params when the body names a field the endpoint doesn't take.
      class UnknownFields < StandardError
        attr_reader :fields

        def initialize(fields)
          @fields = fields
          super("Unknown fields: #{fields.join(", ")}")
        end
      end

      # Raised by #paginate for a cursor that is malformed, tampered with or expired.
      class InvalidCursor < StandardError; end

      # Raised by #paginate when limit is not a whole number.
      class InvalidLimit < StandardError; end

      # Raised for an upload over its limit (see Limits); carries the limit so the answer can name it.
      class PayloadTooLarge < StandardError
        attr_reader :max_bytes

        def initialize(max_bytes)
          @max_bytes = max_bytes
          super("The upload is larger than #{max_bytes} bytes")
        end
      end

      # Raised for a query parameter that has a value the endpoint cannot use.
      class InvalidParameter < StandardError
        attr_reader :parameter

        def initialize(parameter, message)
          @parameter = parameter
          super(message)
        end
      end

      included do
        rescue_from Pundit::NotAuthorizedError do
          render_problem(:forbidden, 403, "Forbidden", "You can see this, but you are not allowed to do that.")
        end
        rescue_from ActiveRecord::RecordNotFound do
          render_problem(:not_found, 404, "Not found", "No such object, or you cannot see it.")
        end
        rescue_from ActionController::ParameterMissing do |error|
          render_problem(:parameter_missing, 422, "Missing parameter", "The parameter '#{error.param}' is required.", parameter: error.param.to_s)
        end
        rescue_from UnknownFields do |error|
          render_problem(:unknown_fields, 422, "Unknown fields", "These fields are not accepted here: #{error.fields.join(", ")}.", fields: error.fields)
        end
        rescue_from InvalidCursor do
          render_problem(:invalid_cursor, 400, "Invalid cursor", "The cursor is malformed or has expired. Start again without it.")
        end
        rescue_from InvalidParameter do |error|
          render_problem(:invalid_parameter, 400, "Invalid parameter", error.message, parameter: error.parameter.to_s)
        end
        rescue_from ActionController::UnknownFormat do
          render_problem(:not_acceptable, 406, "Not acceptable", "This endpoint answers in the formats it lists; ask for one of them.")
        end
        rescue_from PayloadTooLarge do |error|
          render_problem(:payload_too_large, 413, "Payload too large", "The file may be at most #{error.max_bytes / 1.megabyte} MB.", max_bytes: error.max_bytes)
        end
        rescue_from InvalidLimit do
          render_problem(:invalid_limit, 400, "Invalid limit", "limit must be a whole number from 1 to #{Limits::API_PAGE_SIZE_MAX}.")
        end
        rescue_from ActiveRecord::RecordInvalid do |error|
          render_problem(:validation_failed, 422, "Validation failed", error.record.errors.full_messages.to_sentence, errors: error.record.errors.to_hash)
        end
      end

      private

      def insufficient_scope!(scope)
        render_problem(
          :insufficient_scope, 403, "Insufficient scope", "This token cannot #{(scope == ApiToken::READ) ? "read" : "change data"}. It needs the '#{scope}' scope.",
          headers: {"WWW-Authenticate" => %(Bearer error="insufficient_scope", scope="#{scope}", resource_metadata="#{protected_resource_metadata_url}")},
          scope: scope
        )
      end

      # Around filter for actions whose service refuses what it cannot make sense of with an
      # ArgumentError that says what is wrong: that is a 422 with the message.
      def report_argument_errors
        yield
      rescue ArgumentError => error
        render_problem(:invalid_request, 422, "Invalid request", error.message)
      end

      def render_problem(slug, status, title, detail, headers: {}, **extra)
        headers.each { |name, value| response.headers[name] = value }
        body = {type: "#{TYPE_BASE}/#{slug.to_s.tr("_", "-")}", title: title, status: status, detail: detail, request_id: request.request_id}.merge(extra)
        render json: body, status: status, content_type: "application/problem+json"
      end
    end
  end
end
