module Api
  module V2
    # Imports in the v2 contract: create a session, register its files (the answer says where to
    # upload each one), confirm each upload, then start the work, which runs in the background.
    #
    #   POST   /import_sessions                        create
    #   POST   /import_sessions/:id/files              register files, get direct-upload targets
    #   POST   /import_sessions/:id/files/:id/complete confirm a file was uploaded
    #   POST   /import_sessions/:id/start              process (202; poll GET /import_sessions/:id)
    #   POST   /import_sessions/:id/retry              process the failed files again (202)
    #
    # A session is visible to the member who started it and to managers.
    class ImportSessionsController < BaseController
      include ImportSessionActions

      idempotent :create, :start, :retry

      def create
        attrs = body_params(:space_id, :source_format, :settings)
        space = current_organization.spaces.find(attrs.require(:space_id))
        authorize_visible!(space)

        session = current_organization.import_sessions.build(
          space: space, organization_membership: current_organization_membership,
          source_format: attrs[:source_format] || "generic", settings: params[:settings]&.to_unsafe_h || {}
        )
        authorize session, :create?
        session.save!

        response.headers["Location"] = api_v2_import_session_url(session)
        render json: ImportSessionBlueprint.render_as_hash(session), status: :created
      end

      def show
        session = find_session
        render json: ImportSessionBlueprint.render_as_hash(session)
      end

      def destroy
        session = find_session
        authorize session, :destroy?
        session.destroy!

        head :no_content
      end

      def start
        session = find_session
        authorize session, :update?

        if (message = validate_and_trigger_processing(session))
          return render_problem(:import_session_state, 409, "Cannot start", message)
        end

        render json: ImportSessionBlueprint.render_as_hash(session), status: :accepted
      end

      def retry
        session = find_session
        authorize session, :update?
        retry_failed_files!(session)

        render json: ImportSessionBlueprint.render_as_hash(session), status: :accepted
      end

      private

      def find_session
        session = current_organization.import_sessions.find(params[:id])
        authorize_visible!(session)
        session
      end

      def render_session_not_accepting_files(error)
        render_problem(:import_session_state, 409, "Cannot add files", error.message)
      end
    end
  end
end
