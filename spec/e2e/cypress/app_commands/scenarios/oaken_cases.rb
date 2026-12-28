# Seeds opt-in cases from spec/seeds/cases on top of a base scenario:
#   cy.appScenario("oaken_core");
#   cy.appScenario("oaken_cases", { cases: ["public_links", "teams"] });
Oaken.lookup_paths.replace(["spec/seeds"])
Array(command_options && command_options["cases"]).each { |name| Oaken.loader.seed "cases/#{name}" }
