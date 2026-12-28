# Layer 1 of the shared test dataset: users and organizations. E2E specs that only need these load
# it alone (scenario `oaken_people`); everything else builds on it.

users.create :pawel, id: "user_pawel", first_name: "Pawel", last_name: "Wiadomski", email: "pawel@ikigai.systems"
users.create :stefan, id: "user_stefan", first_name: "Stefan", last_name: "Piotrowski", email: "stefan@ikigai.systems"
users.create :maria, id: "user_maria", first_name: "Maria", last_name: "Awaria", email: "maria@ikigai.systems"
users.create :john, id: "user_john", first_name: "John", last_name: "Doe", email: "john@gmail.com"

organizations.create_seed :is, id: "is", name: "Ikigai Systems"
organizations.create_seed :hc, id: "hc", name: "HeroCoders"
organizations.create_seed :another, id: "another", name: "Another"
