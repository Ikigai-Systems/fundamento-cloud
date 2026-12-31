class ImportSessionPolicy < ApplicationPolicy
  # An import lists the paths, sizes and checksums of every file it uploaded, so it is visible
  # only to the member who started it and to managers, who can see every space anyway. Any
  # member used to see every import in the organization, including imports into private spaces
  # they could not open.
  class Scope < ApplicationPolicy::Scope
    def resolve
      sessions = scope.where(organization: user_context.current_organization)
      return sessions if user_context.organization_membership.manager?

      sessions.where(organization_membership: user_context.organization_membership)
    end
  end

  def index?
    user_context.organization_membership.present?
  end

  def show?
    record.organization == user_context.current_organization && owns_or_manages?
  end

  def create?
    user_context.organization_membership.present? && may_change_space?
  end

  def update?
    owns_or_manages? && may_change_space?
  end

  def destroy?
    owns_or_manages?
  end

  private

  # An import creates documents and attachments in its space, so it needs what creating them by
  # hand needs: the right to change the space, not only to see it. Checked again on every step
  # (add files, start, retry), so losing the space also stops an import already under way.
  # The form that starts an import has no space yet (it only lists the ones the member can
  # change), so a session without one is allowed to be opened and is checked when it is created.
  def may_change_space?
    record.space.nil? || SpacePolicy.new(user_context, record.space).update?
  end

  def owns_or_manages?
    record.organization_membership == user_context.organization_membership ||
      user_context.organization_membership.manager?
  end
end
