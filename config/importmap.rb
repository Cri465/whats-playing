# Pin npm packages by running ./bin/importmap

pin "application"
pin "@hotwired/turbo-rails", to: "turbo.min.js"
pin "@hotwired/stimulus", to: "stimulus.min.js"
pin "@hotwired/stimulus-loading", to: "stimulus-loading.js"
pin_all_from "app/javascript/controllers", under: "controllers"
# Leaflet 1.9.4 (https://leafletjs.com), loaded only by pages with a map. Its
# stylesheet and images are in vendor/assets/stylesheets.
pin "leaflet", preload: false # @1.9.4
