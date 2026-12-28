# Opt-in: one API token per organization. Depends on `core`.
#
# `encrypted_token` is an Active Record encrypted attribute. These values only prove that a tenant
# export redacts the column; they are never decrypted.

api_tokens.create :is_pawel, id: "is_pawel", organization: organizations.is, organization_membership: organization_memberships.om_is_pawel, title: "Ikigai CI token", encrypted_token: "is-token-ciphertext"
api_tokens.create :hc_pawel, id: "hc_pawel", organization: organizations.hc, organization_membership: organization_memberships.om_hc_pawel, title: "HeroCoders CI token", encrypted_token: "hc-token-ciphertext"
