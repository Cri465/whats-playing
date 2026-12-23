import { Controller } from "@hotwired/stimulus"

// Fills the cinema search form with a point and submits it.
export default class extends Controller {
  static targets = ["text", "latitude", "longitude", "place", "problem"]

  locate() {
    if (!navigator.geolocation) return this.explain("Your browser can't share your location.")

    this.explain("Finding you…")
    navigator.geolocation.getCurrentPosition(
      ({ coords }) => this.search(coords.latitude, coords.longitude, "your location"),
      (error) => this.explain(this.reason(error)),
      { timeout: 10000, maximumAge: 300000 }
    )
  }

  pick({ detail: { latitude, longitude } }) {
    this.search(latitude, longitude, "the chosen point")
  }

  search(latitude, longitude, place) {
    this.textTarget.value = ""
    this.latitudeTarget.value = latitude.toFixed(5)
    this.longitudeTarget.value = longitude.toFixed(5)
    this.placeTarget.value = place
    this.element.requestSubmit()
  }

  reason(error) {
    if (error.code === error.PERMISSION_DENIED) return "Your browser didn't share your location. Search for a place instead."

    return "Your location couldn't be found. Search for a place instead."
  }

  explain(message) {
    this.problemTarget.textContent = message
  }
}
