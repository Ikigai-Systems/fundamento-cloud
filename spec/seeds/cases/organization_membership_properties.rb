# Opt-in: a per-membership setting on Pawel's "is" membership. Depends on `core`.
#
# The app's only key is last_mention_seen_at, which drives the notifications badge, so seeding it
# would change what other specs see. The endpoint stores any key, so this uses one nothing reads.

organization_membership_properties.create :pawel_sidebar_collapsed, organization_membership: organization_memberships.om_is_pawel, key: "sidebar_collapsed", value: true
