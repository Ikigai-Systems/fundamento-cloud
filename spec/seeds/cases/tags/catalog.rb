# Opt-in: tags in the default "is" space. Depends on `core`.

tags.defaults organization: organizations.is, space: spaces.is_default

tags.create :is_policy, id: "is_policy", name: "policy"
tags.create :is_status_wip, id: "is_status_wip", name: "status/wip"
tags.create :is_status_done, id: "is_status_done", name: "status/done"
tags.create :is_project_nemesis, id: "is_project_nemesis", name: "project/nemesis"
tags.create :is_project_tomorrow, id: "is_project_tomorrow", name: "project/tomorrow"
