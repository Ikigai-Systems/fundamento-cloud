# Checks every response of a v2 request against config/openapi/v2.yml, so the published
# description cannot drift from what the API does. It runs after each request an example makes
# (not just the last), and fails the example at the request that broke the contract.
#
# - The operation is found by method and path; an undocumented one fails.
# - The status must be documented, or fall under the operation's 4XX (a problem response).
# - A JSON body must match the response's schema; a body in another media type must be one the
#   operation lists. Responses without a body (204, 304, a redirect) are only checked for status.
module OpenapiConformance
  DOCUMENT = YAML.safe_load_file(Rails.root.join("config/openapi/v2.yml"), permitted_classes: [], aliases: true).freeze
  SCHEMER = JSONSchemer.openapi(DOCUMENT)

  # [http method, regexp for the path, path template] for every documented operation.
  OPERATIONS = DOCUMENT["paths"].flat_map { |template, item|
    pattern = Regexp.new("\\A/api/v2#{Regexp.escape(template).gsub(/\\\{[^}]+\\\}/, "[^/]+")}\\z")
    item.keys.grep(/\A(get|post|put|patch|delete)\z/).map { |verb| [verb, pattern, template] }
  }.freeze

  Failure = Class.new(StandardError)

  module_function

  def operation_for(verb, path)
    OPERATIONS.find { |operation_verb, pattern, _| operation_verb == verb && pattern.match?(path) }&.last
  end

  def check!(request, response)
    verb = request.request_method.downcase
    path = request.path
    template = operation_for(verb, path)
    raise Failure, "#{verb.upcase} #{path} is not described in config/openapi/v2.yml" unless template

    operation = DOCUMENT["paths"][template][verb]
    status = response.status.to_s
    key = [status, "#{status[0]}XX", "default"].find { |candidate| operation["responses"].key?(candidate) }
    raise Failure, "#{verb.upcase} #{template} answered #{status}, which config/openapi/v2.yml does not describe" unless key

    declared = operation["responses"][key]
    declared = resolve(declared["$ref"]) if declared["$ref"]
    return if response.body.blank? || declared["content"].nil?

    media = response.media_type.to_s
    schema_media = declared["content"].keys.find { |type| type == media || type == "*/*" || (type.end_with?("/*") && media.start_with?(type.delete_suffix("*"))) }
    raise Failure, "#{verb.upcase} #{template} #{status} answered #{media}, which config/openapi/v2.yml does not list (#{declared["content"].keys.join(", ")})" unless schema_media
    return unless media.end_with?("json") && declared["content"][schema_media]["schema"]

    pointer = if operation["responses"][key]["$ref"]
      "#{operation["responses"][key]["$ref"]}/content/#{escape(schema_media)}/schema"
    else
      "#/paths/#{escape(template)}/#{verb}/responses/#{key}/content/#{escape(schema_media)}/schema"
    end
    errors = SCHEMER.ref(pointer).validate(JSON.parse(response.body)).map { |error| "#{error["data_pointer"]}: #{error["error"]}" }
    return if errors.empty?

    raise Failure, "#{verb.upcase} #{path} #{status} does not match config/openapi/v2.yml:\n  #{errors.first(8).join("\n  ")}"
  end

  # A JSON pointer segment inside a URI fragment: "~" and "/" are escaped for the pointer, "+", "{" and "}" for the URI.
  def escape(segment) = segment.gsub("~", "~0").gsub("/", "~1").gsub("+", "%2B").gsub("{", "%7B").gsub("}", "%7D")

  def resolve(ref) = ref.delete_prefix("#/").split("/").reduce(DOCUMENT) { |node, part| node.fetch(part.gsub("~1", "/").gsub("~0", "~")) }

  # Runs the check after every request of an integration session.
  module SessionHook
    def process(*args, **kwargs, &block)
      super.tap { OpenapiConformance.check!(request, response) if request.path.start_with?("/api/v2/") }
    end
  end
end

ActionDispatch::Integration::Session.prepend(OpenapiConformance::SessionHook)
