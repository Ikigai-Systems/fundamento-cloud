require "rails_helper"

RSpec.describe "Api::V2::Spaces", type: :request do
  let(:token) do
    ApiToken.create!(organization: organizations.is, organization_membership: organization_memberships.om_is_pawel, title: "v2 spec")
  end
  let(:headers) { {"Authorization" => "Bearer #{token.encrypted_token}"} }

  describe "GET /api/v2/spaces" do
    it "wraps the list in data and leaves out archived spaces" do
      get "/api/v2/spaces", headers: headers

      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body.keys).to match_array(%w[data next_cursor])
      expect(body["next_cursor"]).to be_nil
      expect(body["data"].map { |space| space["id"] }).not_to include(spaces.is_archived.id)
      expect(body["data"].first.keys).to include("id", "name", "access_mode")
    end

    it "pages with a cursor that continues where the page ended, without repeating or skipping" do
      get "/api/v2/spaces", params: {limit: 1}, headers: headers
      first = response.parsed_body
      expect(first["data"].size).to eq(1)
      expect(first["next_cursor"]).to be_present

      seen = first["data"].map { |space| space["id"] }
      cursor = first["next_cursor"]
      while cursor
        get "/api/v2/spaces", params: {limit: 1, cursor: cursor}, headers: headers
        page = response.parsed_body
        seen += page["data"].map { |space| space["id"] }
        cursor = page["next_cursor"]
      end

      get "/api/v2/spaces", headers: headers
      expect(seen).to eq(response.parsed_body["data"].map { |space| space["id"] })
      expect(seen.uniq).to eq(seen)
    end

    it "rejects a tampered cursor with a problem" do
      get "/api/v2/spaces", params: {limit: 1}, headers: headers
      cursor = response.parsed_body["next_cursor"]

      get "/api/v2/spaces", params: {cursor: cursor.reverse}, headers: headers

      expect(response).to have_http_status(:bad_request)
      expect(response.media_type).to eq("application/problem+json")
      expect(response.parsed_body["type"]).to end_with("/invalid-cursor")
    end

    it "rejects a limit that is not a whole number" do
      get "/api/v2/spaces", params: {limit: "lots"}, headers: headers

      expect(response).to have_http_status(:bad_request)
      expect(response.parsed_body["type"]).to end_with("/invalid-limit")
    end

    it "caps the limit instead of failing" do
      get "/api/v2/spaces", params: {limit: 100_000}, headers: headers

      expect(response).to have_http_status(:ok)
    end

    it "validates with an opaque weak ETag: 304 for an unchanged list, a new body once it changes" do
      get "/api/v2/spaces", headers: headers
      etag = response.headers["ETag"]
      expect(etag).to start_with('W/"')
      expect(response.headers["Vary"]).to include("Authorization").and include("Accept")
      expect(response.headers["Cache-Control"]).to include("no-cache").and include("private")

      get "/api/v2/spaces", headers: headers.merge("If-None-Match" => etag)
      expect(response).to have_http_status(:not_modified)

      spaces.is_default.update!(name: "Renamed for the ETag spec")
      get "/api/v2/spaces", headers: headers.merge("If-None-Match" => etag)
      expect(response).to have_http_status(:ok)
      expect(response.headers["ETag"]).not_to eq(etag)
    end

    it "gives another reader another ETag for the same list" do
      get "/api/v2/spaces", headers: headers
      pawel_etag = response.headers["ETag"]

      stefan_token = ApiToken.create!(organization: organizations.is, organization_membership: organization_memberships.om_is_stefan, title: "v2 spec stefan")
      get "/api/v2/spaces", headers: {"Authorization" => "Bearer #{stefan_token.encrypted_token}"}

      expect(response.headers["ETag"]).not_to eq(pawel_etag)
    end
  end

  describe "token scopes" do
    let(:read_only_token) do
      ApiToken.create!(organization: organizations.is, organization_membership: organization_memberships.om_is_pawel, title: "read only", scopes: %w[read])
    end
    let(:read_only) { {"Authorization" => "Bearer #{read_only_token.encrypted_token}"} }

    it "lets a read-only token read" do
      get "/api/v2/spaces", headers: read_only

      expect(response).to have_http_status(:ok)
    end

    it "refuses a write from a read-only token with a problem naming the scope, and writes nothing" do
      post "/api/v2/spaces", params: {name: "Sneaky"}, as: :json, headers: read_only

      expect(response).to have_http_status(:forbidden)
      expect(response.media_type).to eq("application/problem+json")
      expect(response.headers["WWW-Authenticate"]).to include('error="insufficient_scope"').and include('scope="write"')
      expect(response.parsed_body).to include("type" => end_with("/insufficient-scope"), "scope" => "write")
      expect(organizations.is.spaces.find_by(name: "Sneaky")).to be_nil
    end

    it "answers an expired token like an unknown one" do
      token.update!(expires_at: 1.minute.ago)

      get "/api/v2/spaces", headers: headers

      expect(response).to have_http_status(:unauthorized)
      expect(response.headers["WWW-Authenticate"]).to include('error="invalid_token"')
    end
  end

  describe "rate limits" do
    let(:memory_store) { ActiveSupport::Cache::MemoryStore.new }

    before { allow(Rails).to receive(:cache).and_return(memory_store) }

    it "says where the caller stands on every response" do
      get "/api/v2/spaces", headers: headers

      expect(response.headers["RateLimit-Limit"]).to eq("1200")
      expect(response.headers["RateLimit-Remaining"]).to eq("1199")
      expect(response.headers["RateLimit-Reset"].to_i).to be_between(1, 60)
    end

    it "answers a 429 problem with Retry-After once the budget is spent, and keeps counting reads and writes apart" do
      allow(Api::V2::SpacesController).to receive(:rate_limits).and_return(read: 2, write: 1)

      2.times { get "/api/v2/spaces", headers: headers }
      expect(response).to have_http_status(:ok)

      get "/api/v2/spaces", headers: headers
      expect(response).to have_http_status(:too_many_requests)
      expect(response.media_type).to eq("application/problem+json")
      expect(response.headers["Retry-After"].to_i).to be_between(1, 60)
      expect(response.parsed_body).to include("type" => end_with("/rate-limited"), "retry_after" => response.headers["Retry-After"].to_i)

      post "/api/v2/spaces", params: {name: "Write budget is separate"}, as: :json, headers: headers
      expect(response).to have_http_status(:created)

      post "/api/v2/spaces", params: {name: "Over the write budget"}, as: :json, headers: headers
      expect(response).to have_http_status(:too_many_requests)
    end

    it "counts each user on their own" do
      allow(Api::V2::SpacesController).to receive(:rate_limits).and_return(read: 1, write: 1)
      stefan_token = ApiToken.create!(organization: organizations.is, organization_membership: organization_memberships.om_is_stefan, title: "v2 spec stefan")

      2.times { get "/api/v2/spaces", headers: headers }
      expect(response).to have_http_status(:too_many_requests)

      get "/api/v2/spaces", headers: {"Authorization" => "Bearer #{stefan_token.encrypted_token}"}
      expect(response).to have_http_status(:ok)
    end
  end

  describe "GET /api/v2/spaces/:id" do
    let(:space) { spaces.is_default }

    it "answers the space without its documents" do
      get "/api/v2/spaces/#{space.id}", headers: headers

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include("id" => space.id, "name" => space.name, "access_mode" => space.access_mode)
      expect(response.parsed_body).not_to have_key("documents")
    end

    it "adds the document tree, without the npi duplicate of the id, with include=documents" do
      document = Document.create!(organization: organizations.is, space: space, title: "In the tree")
      space.update!(hierarchy: [{"id" => document.id, "children" => []}])

      get "/api/v2/spaces/#{space.id}", params: {include: "documents"}, headers: headers

      expect(response).to have_http_status(:ok)
      node = response.parsed_body["documents"].find { |n| n["id"] == document.id }
      expect(node).to include("title" => "In the tree", "children" => [])
      expect(node).not_to have_key("npi")
    end

    it "refuses an include it does not know, naming the parameter" do
      get "/api/v2/spaces/#{space.id}", params: {include: "everything"}, headers: headers

      expect(response).to have_http_status(:bad_request)
      expect(response.parsed_body).to include("type" => end_with("/invalid-parameter"), "parameter" => "include")
    end

    it "answers 404 for a space that does not exist" do
      get "/api/v2/spaces/nope", headers: headers

      expect(response).to have_http_status(:not_found)
      expect(response.media_type).to eq("application/problem+json")
    end

    it "changes the ETag when a document joins the tree, but only for the tree" do
      get "/api/v2/spaces/#{space.id}", params: {include: "documents"}, headers: headers
      etag = response.headers["ETag"]
      document = Document.create!(organization: organizations.is, space: space, title: "Added later")

      get "/api/v2/spaces/#{space.id}", params: {include: "documents"}, headers: headers.merge("If-None-Match" => etag)
      expect(response).to have_http_status(:not_modified)

      space.update!(hierarchy: space.hierarchy + [{"id" => document.id, "children" => []}])
      get "/api/v2/spaces/#{space.id}", params: {include: "documents"}, headers: headers.merge("If-None-Match" => etag)
      expect(response).to have_http_status(:ok)
    end
  end

  describe "GET /api/v2/spaces?archived=true" do
    it "lists the archived spaces for a manager, and only those" do
      get "/api/v2/spaces", params: {archived: "true"}, headers: headers

      ids = response.parsed_body["data"].map { |space| space["id"] }
      expect(ids).to include(spaces.is_archived.id)
      expect(ids).not_to include(spaces.is_default.id)
    end
  end

  describe "PATCH /api/v2/spaces/:id" do
    let(:space) { Space.create!(organization: organizations.is, name: "To change", access_mode: :public) }

    it "renames the space and changes its access mode" do
      patch "/api/v2/spaces/#{space.id}", params: {name: "Changed", access_mode: "restricted"}, as: :json, headers: headers

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include("name" => "Changed", "access_mode" => "restricted")
      expect(space.reload).to have_attributes(name: "Changed", access_mode: "restricted")
    end

    it "archives and unarchives with archived: true and false" do
      patch "/api/v2/spaces/#{space.id}", params: {archived: true}, as: :json, headers: headers
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["archived"]).to be(true)
      expect(space.reload).to be_archived

      patch "/api/v2/spaces/#{space.id}", params: {archived: false}, as: :json, headers: headers
      expect(response.parsed_body["archived"]).to be(false)
      expect(space.reload).not_to be_archived
    end

    it "treats archived: true on an archived space as nothing to do" do
      space.update!(archived: true)

      patch "/api/v2/spaces/#{space.id}", params: {archived: true}, as: :json, headers: headers

      expect(response).to have_http_status(:ok)
    end

    it "takes only a real boolean for archived" do
      patch "/api/v2/spaces/#{space.id}", params: {archived: "false"}, as: :json, headers: headers

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body["detail"]).to eq("archived must be true or false.")
      expect(space.reload).not_to be_archived
    end

    it "rejects a field it doesn't know, and a blank name" do
      patch "/api/v2/spaces/#{space.id}", params: {nmae: "Typo"}, as: :json, headers: headers
      expect(response.parsed_body).to include("type" => end_with("/unknown-fields"), "fields" => ["nmae"])

      patch "/api/v2/spaces/#{space.id}", params: {name: ""}, as: :json, headers: headers
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body["type"]).to end_with("/validation-failed")
      expect(space.reload.name).to eq("To change")
    end

    it "does not let a member who isn't a manager archive a space" do
      stefan_token = ApiToken.create!(organization: organizations.is, organization_membership: organization_memberships.om_is_stefan, title: "v2 spec stefan")

      patch "/api/v2/spaces/#{space.id}", params: {archived: true}, as: :json, headers: {"Authorization" => "Bearer #{stefan_token.encrypted_token}"}

      expect(response).to have_http_status(:forbidden)
      expect(space.reload).not_to be_archived
    end

    it "needs the write scope" do
      read_only = ApiToken.create!(organization: organizations.is, organization_membership: organization_memberships.om_is_pawel, title: "read only", scopes: %w[read])

      patch "/api/v2/spaces/#{space.id}", params: {name: "No"}, as: :json, headers: {"Authorization" => "Bearer #{read_only.encrypted_token}"}

      expect(response).to have_http_status(:forbidden)
      expect(space.reload.name).to eq("To change")
    end
  end

  describe "POST /api/v2/spaces" do
    it "takes a flat body and answers 201 with the space" do
      post "/api/v2/spaces", params: {name: "From v2"}, as: :json, headers: headers

      expect(response).to have_http_status(:created)
      expect(response.parsed_body).to include("name" => "From v2")
      expect(organizations.is.spaces.find_by(name: "From v2")).to be_present
    end

    it "rejects a field it doesn't know, naming it, instead of ignoring it" do
      post "/api/v2/spaces", params: {name: "Typo", acces_mode: "restricted"}, as: :json, headers: headers

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.media_type).to eq("application/problem+json")
      expect(response.parsed_body).to include("type" => end_with("/unknown-fields"), "fields" => ["acces_mode"])
      expect(organizations.is.spaces.find_by(name: "Typo")).to be_nil
    end

    it "does not accept the wrapper v1 uses" do
      post "/api/v2/spaces", params: {space: {name: "Wrapped"}}, as: :json, headers: headers

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body["fields"]).to eq(["space"])
    end

    describe "with an Idempotency-Key" do
      let(:idempotent_headers) { headers.merge("Idempotency-Key" => "create-space-1") }

      it "creates once and replays the first answer to a retry" do
        post "/api/v2/spaces", params: {name: "Once"}, as: :json, headers: idempotent_headers
        first = response.parsed_body
        expect(response).to have_http_status(:created)
        expect(response.headers).not_to have_key("Idempotent-Replayed")

        expect {
          post "/api/v2/spaces", params: {name: "Once"}, as: :json, headers: idempotent_headers
        }.not_to change { organizations.is.spaces.count }

        expect(response).to have_http_status(:created)
        expect(response.headers["Idempotent-Replayed"]).to eq("true")
        expect(response.parsed_body).to eq(first)
      end

      it "refuses the same key for a different request" do
        post "/api/v2/spaces", params: {name: "One"}, as: :json, headers: idempotent_headers
        post "/api/v2/spaces", params: {name: "Two"}, as: :json, headers: idempotent_headers

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body["type"]).to end_with("/idempotency-key-reused")
        expect(organizations.is.spaces.find_by(name: "Two")).to be_nil
      end

      it "frees the key when the first attempt failed, so a corrected request can use it" do
        post "/api/v2/spaces", params: {name: ""}, as: :json, headers: idempotent_headers
        expect(response).to have_http_status(:unprocessable_entity)
        expect(ApiIdempotencyKey.count).to eq(0)

        post "/api/v2/spaces", params: {name: "Fixed"}, as: :json, headers: idempotent_headers
        expect(response).to have_http_status(:created)
      end

      it "tells a retry that arrives while the first request is still running to wait" do
        fingerprint = Digest::SHA256.hexdigest("POST /api/v2/spaces\n#{{name: "Slow"}.to_json}")
        ApiIdempotencyKey.create!(organization: organizations.is, user: users.pawel, key: "create-space-1", request_fingerprint: fingerprint)

        post "/api/v2/spaces", params: {name: "Slow"}, as: :json, headers: idempotent_headers

        expect(response).to have_http_status(:conflict)
        expect(response.parsed_body["type"]).to end_with("/idempotency-key-in-use")
        expect(response.headers["Retry-After"]).to eq("1")
      end

      it "starts over once the key is past its retention" do
        post "/api/v2/spaces", params: {name: "Old"}, as: :json, headers: idempotent_headers
        ApiIdempotencyKey.update_all(created_at: 25.hours.ago)

        post "/api/v2/spaces", params: {name: "Old"}, as: :json, headers: idempotent_headers

        # The request ran again instead of replaying the old 201: the name is taken now.
        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.headers).not_to have_key("Idempotent-Replayed")
      end

      it "keeps one user's key from replaying to another" do
        post "/api/v2/spaces", params: {name: "Mine"}, as: :json, headers: idempotent_headers
        stefan_token = ApiToken.create!(organization: organizations.is, organization_membership: organization_memberships.om_is_stefan, title: "v2 spec stefan")

        post "/api/v2/spaces", params: {name: "Mine"}, as: :json, headers: {"Authorization" => "Bearer #{stefan_token.encrypted_token}", "Idempotency-Key" => "create-space-1"}

        expect(response.headers).not_to have_key("Idempotent-Replayed")
      end

      it "rejects a key that is too long" do
        post "/api/v2/spaces", params: {name: "Long"}, as: :json, headers: headers.merge("Idempotency-Key" => "k" * 256)

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body["type"]).to end_with("/invalid-idempotency-key")
      end
    end

    it "answers a failed validation with the field errors" do
      post "/api/v2/spaces", params: {name: ""}, as: :json, headers: headers

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to include("type" => end_with("/validation-failed"))
      expect(response.parsed_body["errors"]).to have_key("name")
    end
  end

  # What the v1 specs pinned that a v2 client relies on as well.
  describe "what v1 already did" do
    def post_space(**body)
      post "/api/v2/spaces", params: body, as: :json, headers: headers
    end

    it "creates a public space with a home document from a name alone" do
      expect { post_space(name: "New Test Space") }.to change(Space, :count).by(1)

      expect(response).to have_http_status(:created)
      expect(response.parsed_body).to include("name" => "New Test Space", "access_mode" => "public", "created_at" => be_present, "updated_at" => be_present)
      expect(Space.find(response.parsed_body["id"]).home_document).to be_present
    end

    it "takes an access mode, restricted included" do
      %w[private restricted].each do |mode|
        post_space(name: "#{mode} space", access_mode: mode)

        expect(response).to have_http_status(:created)
        expect(response.parsed_body["access_mode"]).to eq(mode)
      end
    end

    it "refuses a missing name and a name that is taken in the organization" do
      post_space(access_mode: "public")
      expect(response).to have_http_status(:unprocessable_content)

      post_space(name: spaces.is_default.name)
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["type"]).to end_with("/validation-failed")
    end

    it "answers 403 to a member who is not a manager, and creates nothing" do
      organization_memberships.om_is_pawel.update!(role: :member)

      expect { post_space(name: "Unauthorized Space") }.not_to change(Space, :count)

      expect(response).to have_http_status(:forbidden)
    end

    it "answers 401 without a token" do
      post "/api/v2/spaces", params: {name: "No token"}, as: :json

      expect(response).to have_http_status(:unauthorized)
    end

    it "does not archive a space for a member who is not a manager" do
      organization_memberships.om_is_pawel.update!(role: :member)

      patch "/api/v2/spaces/#{spaces.is_default.id}", params: {archived: true}, as: :json, headers: headers

      expect(response).to have_http_status(:forbidden)
      expect(spaces.is_default.reload).not_to be_archived
    end

    it "does not let a member who is not a manager unarchive a space, nor ask for a state it already has" do
      organization_memberships.om_is_pawel.update!(role: :member)

      patch "/api/v2/spaces/#{spaces.is_archived.id}", params: {archived: false}, as: :json, headers: headers
      expect(response).to have_http_status(:forbidden)
      expect(response.media_type).to eq("application/problem+json")
      expect(spaces.is_archived.reload).to be_archived

      patch "/api/v2/spaces/#{spaces.is_archived.id}", params: {archived: true}, as: :json, headers: headers
      expect(response).to have_http_status(:forbidden)
    end

    it "gives the timestamps on the list and on the space, with or without its documents" do
      get "/api/v2/spaces", headers: headers
      expect(response.parsed_body["data"].first).to include("created_at" => be_present, "updated_at" => be_present)

      ["", "?include=documents"].each do |query|
        get "/api/v2/spaces/#{spaces.is_default.id}#{query}", headers: headers
        expect(response.parsed_body).to include("created_at" => be_present, "updated_at" => be_present)
      end
    end

    it "says why a taken name is refused" do
      post_space(name: spaces.is_default.name)

      expect(response.parsed_body["errors"]["name"].join).to match(/has already been taken/i)
    end
  end
end
