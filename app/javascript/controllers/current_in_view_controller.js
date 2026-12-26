import { Controller } from "@hotwired/stimulus"

// Starts a row that scrolls sideways with its current link in the middle.
export default class extends Controller {
  connect() {
    const current = this.element.querySelector("[aria-current]").getBoundingClientRect()
    const row = this.element.getBoundingClientRect()
    this.element.scrollLeft += current.left + current.width / 2 - (row.left + row.width / 2)
  }
}
