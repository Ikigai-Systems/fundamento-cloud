# Opt-in: the four tables (users, users_tracker, projects, orders) with their columns, rows and
# cells. Depends on `core`. Most specs want exactly this; a spec that adds the layers in stages
# seeds `cases/tables/empty`, `columns`, `rows` and `cells` itself, and never together with this one.

Oaken.loader.seed "cases/tables/empty", "cases/tables/columns", "cases/tables/rows", "cases/tables/cells"
