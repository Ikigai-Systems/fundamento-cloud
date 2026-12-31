# What the v2 API says about a run of an automation. The stored result is JSON text; an error in
# it is what makes a run failed.
class AutomationInvocationBlueprint < Blueprinter::Base
  identifier :id

  fields :invoked_at, :created_at

  field :state do |invocation|
    if invocation.invoked_at.nil?
      "queued"
    elsif AutomationInvocationBlueprint.result_of(invocation)&.key?("error")
      "failed"
    else
      "completed"
    end
  end

  field(:result) { |invocation| AutomationInvocationBlueprint.result_of(invocation) }

  def self.result_of(invocation)
    parsed = JSON.parse(invocation.result.to_s) if invocation.result.present?
    parsed.is_a?(Hash) ? parsed : nil
  rescue JSON::ParserError
    nil
  end
end
