module Api
  module V2
    # The files of an import session (see ImportSessionsController for the whole flow).
    class ImportSessionFilesController < BaseController
      include ImportSessionActions
      include ImportFileActions

      idempotent :create

      def index
        session = find_session
        page = paginate(session.import_files, order: [:relative_path, :id])

        render json: {data: page.records.map { |file| file_json(file) }, next_cursor: page.next_cursor}
      end

      # Registers files (relative_path, checksum, file_size) and answers each with where to upload
      # it. A file already uploaded with the same checksum, or imported by an earlier session into
      # the same space, gets no upload target.
      def create
        attrs = body_params(files: [:relative_path, :checksum, :file_size])
        files = attrs.require(:files)
        session = find_session
        authorize session, :update?

        params[:files] = files
        render json: {data: process_manifest(session)}, status: :created
      end

      def complete
        session = find_session
        import_file = session.import_files.find(params[:id])
        authorize session, :update?

        mark_uploaded!(import_file)

        render json: file_json(import_file)
      end

      private

      def find_session
        session = current_organization.import_sessions.find(params[:import_session_id])
        authorize_visible!(session)
        session
      end

      def file_json(file) = ImportFileBlueprint.render_as_hash(file)

      def render_session_not_accepting_files(error)
        render_problem(:import_session_state, 409, "Cannot add files", error.message)
      end
    end
  end
end
