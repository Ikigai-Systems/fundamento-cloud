# Opt-in: teams with their members. Depends on `core`. `is_engineering` is the only team in "is",
# so a tenant round trip has one to carry.

herocoders = organizations.hc
ikigai = organizations.is

teams.create :hc_administrators, organization: herocoders, name: "Administrators", shortcut: "@admins"
teams.create :is_engineering, organization: ikigai, name: "Engineering", shortcut: "@engineering"

team_memberships.create :hc_administrators_membership_1, organization: herocoders, team: teams.hc_administrators, member: organization_memberships.om_hc_stefan
team_memberships.create :hc_administrators_membership_2, organization: herocoders, team: teams.hc_administrators, member: organization_memberships.om_hc_pawel
team_memberships.create :is_engineering_membership_pawel, organization: ikigai, team: teams.is_engineering, member: organization_memberships.om_is_pawel
team_memberships.create :is_engineering_membership_stefan, organization: ikigai, team: teams.is_engineering, member: organization_memberships.om_is_stefan
