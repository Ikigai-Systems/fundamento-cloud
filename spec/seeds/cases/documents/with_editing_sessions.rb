# Opt-in: who edited the shared documents, and when. Depends on `core`.

document_editing_sessions.create :session_pawel_draft, id: "des_pawel_1", document: documents.draft, member: organization_memberships.om_is_pawel, connected_at: 2.hours.ago, disconnected_at: 1.hour.ago, edited: true
document_editing_sessions.create :session_stefan_draft, id: "des_stefan_1", document: documents.draft, member: organization_memberships.om_is_stefan, connected_at: 2.hours.ago, disconnected_at: 1.hour.ago, edited: false
# Still connected.
document_editing_sessions.create :session_pawel_published, id: "des_pawel_2", document: documents.published, member: organization_memberships.om_is_pawel, connected_at: 30.minutes.ago, edited: true
