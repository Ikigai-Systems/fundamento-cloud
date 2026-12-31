module Api
  module V2
    # The OpenAPI 3.1 description of the v2 API (config/openapi/v2.yml), the one v2 endpoint that
    # needs no token. The request specs check every v2 response against it.
    class OpenapiController < ActionController::API
      def show
        expires_in 1.hour, public: true
        render json: self.class.document if stale?(etag: self.class.document_digest, public: true)
      end

      def self.document
        @document ||= YAML.safe_load_file(Rails.root.join("config/openapi/v2.yml"), permitted_classes: [], aliases: true).freeze
      end

      def self.document_digest
        @document_digest ||= Digest::SHA256.hexdigest(document.to_json)
      end
    end
  end
end
