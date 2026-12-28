# Layer 2: memberships and spaces, on top of `people`. Scenario `oaken_base`.

ikigai = organizations.is
herocoders = organizations.hc

organization_memberships.create :om_is_pawel, id: "om_is_pawel", organization: ikigai, user: users.pawel, role: :manager
organization_memberships.create :om_is_stefan, id: "om_is_stefan", organization: ikigai, user: users.stefan, role: :member
organization_memberships.create :om_hc_pawel, id: "om_hc_pawel", organization: herocoders, user: users.pawel, role: :manager
organization_memberships.create :om_hc_stefan, id: "om_hc_stefan", organization: herocoders, user: users.stefan, role: :member
organization_memberships.create :om_hc_maria, id: "om_hc_maria", organization: herocoders, user: users.maria, role: :member

spaces.with hierarchy: [] do
  it.create_seed :is_default, id: "is_default", organization: ikigai, name: "Default IS", access_mode: :public
  it.create_seed :is_stefans, id: "is_stefans", organization: ikigai, name: "Stefan's Private Space", access_mode: :private
  it.create_seed :is_archived, id: "is_archived", organization: ikigai, name: "Archived IS Space", access_mode: :public, archived: true
  it.create_seed :hc_default, id: "hc_default", organization: herocoders, name: "Default HC", access_mode: :public
  it.create_seed :hc_restricted, id: "hc_restricted", organization: herocoders, name: "Restricted HC", access_mode: :restricted
  it.create_seed :hc_pawels, id: "hc_pawels", organization: herocoders, name: "Pawel's Private Space", access_mode: :private
  it.create_seed :hc_administrators, id: "hc_administrators", organization: herocoders, name: "Administrators Space", access_mode: :private
  it.create_seed :hc_archived, id: "hc_archived", organization: herocoders, name: "Archived HC Space", access_mode: :public, archived: true
end
