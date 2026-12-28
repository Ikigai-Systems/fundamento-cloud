require "rails_helper"

RSpec.describe DocumentsController, type: :request do
  let(:pawel) { users.pawel }
  let(:ikigai_systems) { organizations.is }
  let(:is_default_space) { spaces.is_default }
  let(:draft_document) { documents.draft }

  describe "GET /d/:id" do
    context "when authenticated" do
      before do
        sign_in pawel
        post select_organization_path(ikigai_systems)
      end

      it "accesses document via id parameter with JSON format" do
        get document_path(draft_document, format: :json)

        expect(response).to have_http_status(:ok)
        json_response = JSON.parse(response.body)
        expect(json_response["id"]).to eq(draft_document.id)
      end

      # Table cells and mentions tell "deleted" from "no access" by these two statuses.
      it "answers 403 with JSON for a document in a space the user can't open" do
        sign_in users.stefan
        post select_organization_path(ikigai_systems)
        private_space = ikigai_systems.spaces.create!(name: "Locked Room", access_mode: :private)
        document = private_space.documents.create!(title: "Secret Checklist", organization: ikigai_systems)

        get document_path(document, format: :json)

        expect(response).to have_http_status(:forbidden)
        expect(response.body).not_to include("Secret Checklist")
      end

      it "answers 404 with JSON for a trashed document" do
        draft_document.trash!

        get document_path(draft_document, format: :json)

        expect(response).to have_http_status(:not_found)
      end
    end
  end

  describe "GET /d.json?mention=true" do
    before do
      sign_in pawel
      post select_organization_path(ikigai_systems)
    end

    it "returns color for a colored document and nil for an uncolored one" do
      draft_document.update!(color: "crimson")

      get documents_path(format: :json, mention: true)

      rows = JSON.parse(response.body).index_by { _1["id"] }
      expect(rows[draft_document.id]["color"]).to eq("crimson")
      expect(rows.except(draft_document.id).values.map { _1["color"] }.uniq).to eq([nil])
    end
  end

  describe "GET /d/:id/edit" do
    context "when authenticated" do
      before do
        sign_in pawel
        post select_organization_path(ikigai_systems)
      end

      it "accesses document edit via id parameter" do
        # Skip full rendering by checking controller processing
        allow_any_instance_of(DocumentsController).to receive(:render)
        get edit_document_path(draft_document)

        expect(response).to have_http_status(:ok)
      end
    end
  end

  describe "POST /d/:id/move" do
    context "when authenticated with turbo frame" do
      before do
        sign_in pawel
        post select_organization_path(ikigai_systems)
      end

      it "moves document via id parameter" do
        other_space = ikigai_systems.spaces.create!(name: "Other Space")

        post move_document_path(draft_document),
          params: { document: { space_id: other_space.id } },
          headers: { "Turbo-Frame" => "edit_document_#{draft_document.id}" }

        expect(response).to have_http_status(:ok)
        draft_document.reload
        expect(draft_document.space_id).to eq(other_space.id)
      end

      context "when the document has children" do
        let(:destination_space) { ikigai_systems.spaces.create!(name: "Destination Space", access_mode: :public) }
        let(:parent) { is_default_space.documents.create!(title: "Parent", organization: ikigai_systems) }
        let(:child) { is_default_space.documents.create!(title: "Child", organization: ikigai_systems) }
        let(:grandchild) { is_default_space.documents.create!(title: "Grandchild", organization: ikigai_systems) }
        let(:sibling) { is_default_space.documents.create!(title: "Sibling", organization: ikigai_systems) }

        before do
          is_default_space.update!(hierarchy: [
            {
              "id" => parent.id,
              "children" => [
                { "id" => child.id, "children" => [{ "id" => grandchild.id, "children" => [] }] }
              ]
            },
            { "id" => sibling.id, "children" => [] }
          ])

          post move_document_path(parent),
            params: { document: { space_id: destination_space.id } },
            headers: { "Turbo-Frame" => "edit_document_#{parent.id}" }
        end

        it "reassigns the whole subtree to the destination space" do
          expect(response).to have_http_status(:ok)

          expect([parent, child, grandchild].map { |document| document.reload.space_id })
            .to all(eq(destination_space.id))
        end

        it "leaves documents outside the subtree in the source space" do
          expect(sibling.reload.space_id).to eq(is_default_space.id)
        end

        it "removes the whole subtree from the source hierarchy" do
          expect(is_default_space.reload.hierarchy).to eq([
            { "id" => sibling.id, "children" => [] }
          ])
        end

        it "appends the subtree to the destination hierarchy with its nesting intact" do
          expect(destination_space.reload.hierarchy).to eq([
            {
              "id" => parent.id,
              "children" => [
                { "id" => child.id, "children" => [{ "id" => grandchild.id, "children" => [] }] }
              ]
            }
          ])
        end
      end
    end
  end

  describe "GET /d/:id/hierarchy" do
    context "when authenticated with turbo frame" do
      before do
        sign_in pawel
        post select_organization_path(ikigai_systems)
      end

      it "accesses document hierarchy via id parameter" do
        get hierarchy_document_path(draft_document),
          headers: { "Turbo-Frame" => "document_hierarchy" }

        expect(response).to have_http_status(:ok)
      end
    end
  end

  describe "PATCH /d/:id" do
    context "when authenticated" do
      before do
        sign_in pawel
        post select_organization_path(ikigai_systems)
      end

      it "updates document via id parameter" do
        patch document_path(draft_document, format: :json),
          params: { document: { title: "Updated Title" } }

        draft_document.reload
        expect(draft_document.title).to eq("Updated Title")
      end

      context "archiving" do
        let(:space) { is_default_space }
        let(:child) { documents.published }
        let(:grandchild) { space.documents.create!(title: "Grandchild", organization: ikigai_systems) }
        let(:trashed_child) { space.documents.create!(title: "Trashed", organization: ikigai_systems) }
        let(:sibling) { space.documents.create!(title: "Sibling", organization: ikigai_systems) }

        before do
          trashed_child.trash!
          space.update!(hierarchy: [
            { "id" => draft_document.id, "children" => [
              { "id" => child.id, "children" => [{ "id" => grandchild.id, "children" => [] }] },
              { "id" => trashed_child.id, "children" => [] }
            ] },
            { "id" => sibling.id, "children" => [] }
          ])
        end

        it "archives every descendant with the document and leaves others alone" do
          patch document_path(draft_document), params: { document: { archived: true } }

          expect([draft_document, child, grandchild].map { _1.reload.archived }).to all(be(true))
          expect(trashed_child.reload.archived).to be(false)
          expect(sibling.reload.archived).to be(false)
          expect(flash[:notice]).to eq("Document and its 2 descendants have been archived.")
        end

        it "uses the singular for a single descendant" do
          space.update!(hierarchy: [{ "id" => draft_document.id, "children" => [{ "id" => child.id, "children" => [] }] }])

          patch document_path(draft_document), params: { document: { archived: true } }

          expect(flash[:notice]).to eq("Document and its 1 descendant have been archived.")
        end

        it "archives a document without children on its own" do
          patch document_path(sibling), params: { document: { archived: true } }

          expect(sibling.reload.archived).to be(true)
          expect(draft_document.reload.archived).to be(false)
          expect(flash[:notice]).to eq("Document has been archived.")
        end

        it "does not touch the children when restoring" do
          child.update!(archived: true)

          patch document_path(draft_document), params: { document: { archived: false } }

          expect(child.reload.archived).to be(true)
        end
      end

      context "color" do
        let(:all_names) { HasColor::NAMES.join(", ") }

        def patch_color(document, color)
          patch document_path(document, format: :json), params: { document: { color: color } }, as: :json
        end

        it "sets the color and returns its name" do
          patch_color(draft_document, "Indigo")

          expect(response).to have_http_status(:ok)
          expect(response.parsed_body["color"]).to eq("indigo")
          expect(draft_document.reload.color).to eq("indigo")
        end

        it "clears the color with an empty string" do
          draft_document.update!(color: "blue")

          patch_color(draft_document, "")

          expect(response).to have_http_status(:ok)
          expect(response.parsed_body["color"]).to be_nil
          expect(draft_document.reload.color).to be_nil
        end

        it "leaves the color unchanged when omitted" do
          draft_document.update!(color: "blue")

          patch document_path(draft_document, format: :json), params: { document: { title: "Renamed" } }

          expect(response.parsed_body["color"]).to eq("blue")
          expect(draft_document.reload.color).to eq("blue")
        end

        it "rejects an unknown color with 422 and a message naming the eight colors" do
          draft_document.update!(color: "blue")

          patch_color(draft_document, "chartreuse")

          expect(response).to have_http_status(:unprocessable_entity)
          expect(response.parsed_body["errors"]["base"]).to eq("Color must be one of: #{all_names}")
          expect(draft_document.reload.color).to eq("blue")
        end

        it "rejects a color that isn't a string with 422" do
          [5, true].each do |value|
            patch_color(draft_document, value)

            expect(response).to have_http_status(:unprocessable_entity)
            expect(response.parsed_body["errors"]["base"]).to eq("Color must be one of: #{all_names}")
          end
          expect(draft_document.reload.color).to be_nil
        end

        it "rejects a user without edit permission and leaves the color alone" do
          sign_in users.stefan
          post select_organization_path(ikigai_systems)
          private_space = ikigai_systems.spaces.create!(name: "Locked Room", access_mode: :private)
          document = private_space.documents.create!(title: "Secret", organization: ikigai_systems, color: "blue")

          patch_color(document, "crimson")

          expect(response).to have_http_status(:forbidden)
          expect(document.reload.color).to eq("blue")
        end

        it "always includes color in the document JSON" do
          get document_path(draft_document, format: :json)

          expect(response.parsed_body).to have_key("color")
          expect(response.parsed_body["color"]).to be_nil
        end
      end
    end
  end

  # Every controller that loads a document by param goes through LoadDocument, so this
  # is the one place that decides whether a trashed document is still reachable.
  # The hierarchy JSON keeps a trashed document's node, so the ids it yields are no
  # longer guaranteed to resolve. `find` on an array raises unless every id is found --
  # which would turn one trashed child into a broken page for its parent.
  describe "listing a document's children when one is trashed" do
    before do
      sign_in pawel
      post select_organization_path(ikigai_systems)
      is_default_space.update!(hierarchy: [
        { "id" => draft_document.id, "children" => [{ "id" => documents.published.id, "children" => [] }] }
      ])
      documents.published.trash!(by: pawel)
    end

    it "omits the trashed child instead of failing" do
      get hierarchy_document_path(draft_document), headers: { "Turbo-Frame" => "content" }

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include(documents.published.title)
    end
  end

  describe "comments on blocks the document no longer has" do
    before { seed "cases/documents/with_version" }

    let(:document) { documents.published }
    let(:removed_block_id) { "db948229-12cb-4357-92dc-94494df434ef" }

    before do
      sign_in pawel
      post select_organization_path(ikigai_systems)
    end

    def comment_on(block_id)
      document.comments.create!(
        organization: ikigai_systems,
        organization_membership: organization_memberships.om_is_pawel,
        content: [{"type" => "paragraph", "content" => []}],
        anchor_block_id: block_id
      )
    end

    it "are listed out of the way, with their number" do
      document.versions.create!(created_by: pawel, content_blocks: document.current_blocks.reject { |block| block["id"] == removed_block_id })
      comment_on(removed_block_id)

      get document_path(document)

      expect(response.body).to include("Comments on removed blocks (1)")
    end

    it "have no section while every commented block is still there" do
      comment_on("initialBlockId")

      get document_path(document)

      expect(response.body).not_to include("Comments on removed blocks")
    end
  end

  describe "opening a trashed document" do
    before do
      sign_in pawel
      post select_organization_path(ikigai_systems)
      draft_document.trash!(by: pawel)
    end

    it "is not found" do
      get document_path(draft_document)

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "DELETE /d/:id" do
    context "when authenticated" do
      before do
        sign_in pawel
        post select_organization_path(ikigai_systems)
      end

      it "trashes the document instead of destroying it" do
        expect {
          delete document_path(draft_document)
        }.not_to change(Document, :count)

        expect(draft_document.reload).to be_trashed
        expect(draft_document.deleted_by_id).to eq(pawel.id)
      end

      it "hides the trashed document from the space" do
        delete document_path(draft_document)

        expect(is_default_space.documents.kept).not_to include(draft_document)
      end

    end
  end

  describe "GET /d/:id/edit with Turbo-Frame: content header" do
    context "when authenticated" do
      before do
        sign_in pawel
        post select_organization_path(ikigai_systems)
      end

      it "renders the content_frame layout (contains frame tag, no left sidebar)" do
        get edit_document_path(draft_document),
          headers: { "Turbo-Frame" => "content" }

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('id="content"')
        expect(response.body).not_to include('id="space-sidebar"')
      end

      it "includes the content_sidebar frame for the document" do
        get edit_document_path(draft_document),
          headers: { "Turbo-Frame" => "content" }

        expect(response.body).to include('id="content_sidebar"')
      end
    end
  end

  describe "GET /d/:id/edit without Turbo-Frame: content header" do
    context "when authenticated" do
      before do
        sign_in pawel
        post select_organization_path(ikigai_systems)
      end

      it "renders full layout including left sidebar on direct access" do
        get edit_document_path(draft_document)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('id="space-sidebar"')
      end

      it "does not use content_frame layout for other frame requests" do
        get hierarchy_document_path(draft_document),
          headers: { "Turbo-Frame" => "document_hierarchy_#{draft_document.id}" }

        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include('id="content"')
      end
    end
  end
end
