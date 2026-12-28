# Opt-in: one upload in progress in "is" and one finished import in "hc". Depends on `core`.

import_sessions.create :is_session_uploading, id: "issession01", organization: organizations.is, space: spaces.is_default, organization_membership: organization_memberships.om_is_pawel, status: :uploading, source_format: "obsidian", path_map: {}, settings: {}, expires_at: 7.days.from_now
import_sessions.create :hc_session_completed, id: "hcsession01", organization: organizations.hc, space: spaces.hc_default, organization_membership: organization_memberships.om_hc_pawel, status: :completed, source_format: "generic", path_map: {}, settings: {}, expires_at: 7.days.from_now, completed_processing_at: 1.hour.ago
