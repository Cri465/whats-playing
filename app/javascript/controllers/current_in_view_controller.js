import { Controller } from "@hotwired/stimulus"

// Starts a row that scrolls sideways with its current link in the middle.
export default class extends Controller {
  connect() {
    const link = this.element.querySelector("[aria-current]")
    // Turbo's copy of a film's page has none once the film has nothing left.
    if (!link) return

    const current = link.getBoundingClientRect()
    const row = this.element.getBoundingClientRect()
    this.element.scrollLeft += current.left + current.width / 2 - (row.left + row.width / 2)
  }
}
