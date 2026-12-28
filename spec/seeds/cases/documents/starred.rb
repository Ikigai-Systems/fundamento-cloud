# Opt-in: each organization's member Pawel has document one starred. Depends on `core`.

favorites.create :hc_favorite_1, id: "hc_favorite_1", organization_membership: organization_memberships.om_hc_pawel, object: documents.draft
favorites.create :is_favorite_1, id: "is_favorite_1", organization_membership: organization_memberships.om_is_pawel, object: documents.draft
