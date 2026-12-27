import { Controller } from "@hotwired/stimulus"

// Keeps the cinema just followed or unfollowed where it was on the screen when the
// page is updated in place, as the list of your cinemas above it grows or shrinks.
export default class extends Controller {
  choose({ target }) {
    this.row = target.closest("li")
  }

  measure() {
    this.top = this.row?.getBoundingClientRect().top
  }

  restore() {
    if (this.row?.isConnected) scrollBy(0, this.row.getBoundingClientRect().top - this.top)
    this.row = null
  }
}
