# Opt-in: an OAuth application with one grant and one access token for Pawel in "is". Depends on `core`.
#
# The application is global rather than per-tenant (oauth_applications is in
# Tenant::TableRegistry::GLOBAL and is never exported); it is here so the grant and token have a
# parent. Both reach the tenant through organization_membership_id, *not* resource_owner_id, which
# points at users: an export built on the wrong column once contained zero OAuth records and said
# nothing. The export redacts `token` and `refresh_token`, so a restore withholds these tables
# rather than putting back credentials nothing can redeem.
#
# Doorkeeper stores only SHA-256 digests (`hash_token_secrets`, `hash_application_secrets`) and
# replaces a token handed to `create` with a random one. So the grant and the token are inserted
# with `upsert`, which skips that callback, holding the digest of what a spec presents, e.g.
# "is-access-token" as the bearer token.

oauth_applications.create :mcp, id: 9301, name: "Fundamento MCP", uid: "mcp-client-uid", secret: Digest::SHA256.hexdigest("mcp-client-secret"), redirect_uri: "https://example.test/callback", scopes: "mcp", confidential: true

oauth_access_grants.upsert :is_pawel, id: "grant_is_pawel", application_id: oauth_applications.mcp.id, organization_membership_id: organization_memberships.om_is_pawel.id, resource_owner_id: users.pawel.id, token: Digest::SHA256.hexdigest("is-grant-token"), expires_in: 600, redirect_uri: "https://example.test/callback", scopes: "mcp", created_at: 10.minutes.ago

oauth_access_tokens.upsert :is_pawel, id: "token_is_pawel", application_id: oauth_applications.mcp.id, organization_membership_id: organization_memberships.om_is_pawel.id, resource_owner_id: users.pawel.id, token: Digest::SHA256.hexdigest("is-access-token"), refresh_token: Digest::SHA256.hexdigest("is-refresh-token"), expires_in: 7200, scopes: "mcp", created_at: 10.minutes.ago
