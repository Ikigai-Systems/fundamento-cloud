# Opt-in: organization members added directly to spaces. Depends on `core`.

ikigai = organizations.is
herocoders = organizations.hc

space_memberships.create :is_stefans_membership_1, organization: ikigai, space: spaces.is_stefans, member: organization_memberships.om_is_stefan, role: :manager
space_memberships.create :is_archived_membership_2, organization: ikigai, space: spaces.is_archived, member: organization_memberships.om_is_stefan, role: :manager
space_memberships.create :hc_pawels_membership_1, organization: herocoders, space: spaces.hc_pawels, member: organization_memberships.om_hc_pawel, role: :manager
