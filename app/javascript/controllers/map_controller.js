import { Controller } from "@hotwired/stimulus"

const WHOLE_UK = [[49.8, -8.7], [60.9, 1.8]]

// A map to pick a point on. Dispatches map:pick with the point clicked.
export default class extends Controller {
  static values = { latitude: Number, longitude: Number }

  async connect() {
    const leaflet = await import("leaflet")
    // The page may have moved on, or connected twice, while Leaflet loaded.
    if (!this.element.isConnected || this.map) return

    this.map = leaflet.map(this.element)
    leaflet.tileLayer("https://tile.openstreetmap.org/{z}/{x}/{y}.png", {
      maxZoom: 19,
      attribution: '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> contributors'
    }).addTo(this.map)

    if (this.hasLatitudeValue && this.hasLongitudeValue) {
      const point = [this.latitudeValue, this.longitudeValue]
      this.map.setView(point, 10)
      leaflet.circleMarker(point, { radius: 8 }).addTo(this.map)
    } else {
      this.map.fitBounds(WHOLE_UK)
    }

    this.map.on("click", ({ latlng }) => {
      const { lat, lng } = latlng.wrap()
      this.dispatch("pick", { detail: { latitude: lat, longitude: lng } })
    })
  }

  // Leaves the map alone when the page is updated in place, as Leaflet drew it.
  keep(event) {
    if (event.target === this.element) event.preventDefault()
  }

  disconnect() {
    this.map?.remove()
    this.map = null
  }
}
