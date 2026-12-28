# Oaken setup for the test dataset: defaults and helpers. The dev seeds' own setup (db/seeds/setup.rb)
# is not loaded in specs or E2E, so a change to the dev seeds can't break them.

# Oaken guesses the class for `object_tags` by trying `Object::Tag` first, and Ruby resolves that to
# the top-level `Tag`. Register the Object* models by hand so each stash is the model its name says.
register ObjectTag
register ObjectComment
register ObjectReaction
register ObjectReference
# These classes live under another namespace than their table name suggests.
register DeviseInvitable::Invitation, as: :devise_invitations
register Doorkeeper::Application, as: :oauth_applications
register Doorkeeper::AccessGrant, as: :oauth_access_grants
register Doorkeeper::AccessToken, as: :oauth_access_tokens

section :user_defaults do
  users.defaults password: "password"

  # Auto-confirm users (Devise confirmable) and provide unique_by default
  def users.create(label = nil, unique_by: :email, **attrs)
    record = super(label, unique_by: unique_by, **attrs)
    record.confirm unless record.confirmed?
    record
  end
end

section :organization_helpers do
  # Create org without the after_create :create_default_space callback
  def organizations.create_seed(label = nil, **attrs)
    Organization.skip_callback(:create, :after, :create_default_space)
    create(label, **attrs)
  ensure
    Organization.set_callback(:create, :after, :create_default_space)
  end
end

section :space_helpers do
  # Create space without the after_create :create_home_document! callback
  def spaces.create_seed(label = nil, **attrs)
    Space.skip_callback(:create, :after, :create_home_document!)
    create(label, **attrs)
  ensure
    Space.set_callback(:create, :after, :create_home_document!)
  end
end
