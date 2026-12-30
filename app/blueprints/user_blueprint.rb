class UserBlueprint < Blueprinter::Base
  identifier :id

  fields :first_name, :last_name, :created_at, :updated_at

  # What the REST API shows about a user to other members of the organization.
  # An explicit list on purpose: rendering the model itself would also expose
  # every column added to it later, including the one that signs a user in.
  view :api do
    field :email
  end

  # The signed-in user as the editor reads it from a Stimulus value, which is not converted to
  # camelCase on the way in, so these keys already are.
  view :react do
    exclude :first_name
    exclude :last_name
    exclude :created_at
    exclude :updated_at

    field :email
    field :first_name, name: :firstName
    field :last_name, name: :lastName
    field :organization_role, name: :organizationRole
    field :created_at, name: :createdAt
    field :updated_at, name: :updatedAt
  end

  view :formula do
    fields :display_name do |user|
      "#{first_name} #{last_name}"
    end
  end

  # What React needs to draw a user the way the UserAvatar component does: the
  # uploaded picture, or initials from the display name (which falls back to
  # the email).
  view :with_avatar do
    field :display_name

    field :avatar_url do |user|
      Rails.application.routes.url_helpers.polymorphic_url(user.avatar_variant(:md), only_path: true) if user.avatar.attached?
    end
  end
end
