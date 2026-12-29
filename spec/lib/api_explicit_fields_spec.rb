require "rails_helper"

# A response built from a model (render json: @user, record.attributes) exposes every
# column the model ever gets, including ones added later that must stay private. API
# controllers and MCP tools describe their output field by field, usually through a
# Blueprint.
RSpec.describe "API responses list their fields" do
  sources = Dir[Rails.root.join("app/controllers/api/**/*.rb"), Rails.root.join("app/tools/**/*.rb")]

  it "finds the files it checks" do
    expect(sources).not_to be_empty
  end

  sources.each do |path|
    it "#{Pathname(path).relative_path_from(Rails.root)} does not render a model as it is" do
      offenders = File.readlines(path).each_with_index.filter_map do |line, index|
        next if line.lstrip.start_with?("#")

        "#{index + 1}: #{line.strip}" if line.match?(/render json: @?[a-z_]+(\s*,.*)?\s*$/) && !line.match?(/render json: (nil|result)\b/) ||
          line.match?(/\.attributes\b|serializable_hash/)
      end

      expect(offenders).to be_empty, "Render explicit fields (a Blueprint or a hash) instead of the model:\n#{offenders.join("\n")}"
    end
  end
end
