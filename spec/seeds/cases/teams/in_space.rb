# Opt-in: the Administrators team added to its space. Depends on `core` and `cases/teams/with_members`.

space_memberships.create :hc_administrators_membership_1, organization: organizations.hc, space: spaces.hc_administrators, member: teams.hc_administrators, role: :manager
