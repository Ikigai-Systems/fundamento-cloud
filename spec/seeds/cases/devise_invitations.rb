# Opt-in: one pending invitation. Depends on `core`.
#
# invitation_token, invite_key, invite_key_digest and email are all redacted by the tenant export, so
# this table is withheld on restore: an invitation without its token can never be accepted.

devise_invitations.create :is_newcomer,
  organization: organizations.is,
  invitable_type: "User",
  invited_by_type: "User",
  invited_by_id: users.pawel.id,
  invitation_token: "is-invitation-token",
  email: "newcomer@ikigai.test",
  invite_key: { "email" => "newcomer@ikigai.test" },
  invitation_created_at: 1.day.ago,
  invitation_sent_at: 1.day.ago
