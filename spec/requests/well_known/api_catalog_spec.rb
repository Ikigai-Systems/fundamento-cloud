require "rails_helper"

RSpec.describe "API catalog", type: :request do
  it "points a client that has only the host to the description and the guide of the REST API" do
    get "/.well-known/api-catalog"

    expect(response).to have_http_status(:ok)
    expect(response.media_type).to eq("application/linkset+json")
    expect(JSON.parse(response.body)["linkset"]).to eq([
      {
        "anchor" => "http://www.example.com/api/v2",
        "service-desc" => [{"href" => "http://www.example.com/api/v2/openapi.json", "type" => "application/vnd.oai.openapi+json"}],
        "service-doc" => [{"href" => "https://docs.fundamento.it/guide/api", "type" => "text/html"}],
      },
    ])
  end

  it "needs no sign in, and what it points to is there" do
    get "/.well-known/api-catalog"
    description = JSON.parse(response.body).dig("linkset", 0, "service-desc", 0, "href")

    get URI(description).path

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body["openapi"]).to start_with("3.1")
  end
end
