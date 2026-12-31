# Every ceiling the app enforces on what a caller sends or asks for, in one place: how big a
# file may be, how large a table may grow, how many items a page holds, how many requests a
# user may make. Change a number here and it changes everywhere it is checked; a number that
# is not here is not a limit this app imposes.
#
# Not here, on purpose: how long things are kept (trash, invitations, idempotency keys,
# cursors) are lifetimes, not ceilings, and stay next to the code that expires them.
# Limits set outside the app (the load balancer's idle timeout, the browser upload's file
# count in import_upload_controller.js) live where they are enforced and are named in
# docs/ or the infra repo.
module Limits
  # --- Files -------------------------------------------------------------------------------

  # One file sent as an attachment, from the editor (POST /attachments) or the API
  # (POST /api/v2/attachments). Bigger answers 413.
  ATTACHMENT_UPLOAD_BYTES = 50.megabytes

  # A .docx or .odt turned into a document by Pandoc.
  DOCUMENT_CONVERSION_BYTES = 50.megabytes

  # A user's profile picture.
  AVATAR_BYTES = 5.megabytes

  # The largest attachment the MCP tool read_attachment opens.
  ATTACHMENT_READ_BYTES = 10.megabytes

  # A request forwarded to the analytics proxy.
  ANALYTICS_BODY_BYTES = 1.megabyte

  # --- Tables ------------------------------------------------------------------------------

  # Design ceilings for the versioning work: a snapshot of a table this size is roughly
  # 10-20 MB gzipped, which the streaming snapshot builder handles and anything larger does
  # not. Enforced at every entry point that can grow a table.
  TABLE_ROWS = 50_000
  TABLE_COLUMNS = 200
  TABLE_CELL_CHARS = 100_000

  # --- Page sizes --------------------------------------------------------------------------

  # Items in a page of the v2 API when limit is not given, and the most limit may ask for.
  API_PAGE_SIZE = 50
  API_PAGE_SIZE_MAX = 100

  # The most results a search page holds, for MCP and the API.
  SEARCH_PAGE_SIZE_MAX = 100

  # Rows read_table returns by default, and the most it will.
  MCP_TABLE_ROWS = 100
  MCP_TABLE_ROWS_MAX = 1000

  # --- Request budgets ---------------------------------------------------------------------

  # Per user, per window, counted in the shared cache. Past it the v2 API answers 429.
  API_RATE_WINDOW = 1.minute
  API_READS_PER_WINDOW = 1200
  API_WRITES_PER_WINDOW = 300

  # POST /api/v2/formulas/eval can run actions, so its writes have a smaller budget.
  API_FORMULA_EVALS_PER_WINDOW = 60
end
