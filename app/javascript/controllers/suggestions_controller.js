import { Controller } from "@hotwired/stimulus"

const WAIT = 150
const SHORTEST = 2

// Drops places down under a search box as someone types. Dispatches
// suggestions:pick with the one chosen.
export default class extends Controller {
  static targets = ["input", "list"]
  static values = { url: String }

  disconnect() {
    this.close()
  }

  input() {
    this.cancel()
    const text = this.inputTarget.value
    if (text.trim().length < SHORTEST) return this.close()

    this.timer = setTimeout(() => this.suggest(text), WAIT)
  }

  async suggest(text) {
    this.request = new AbortController()
    try {
      const response = await fetch(`${this.urlValue}?${new URLSearchParams({ q: text })}`, {
        // Marked as from a script, so a signed-out one is just refused.
        headers: { "X-Requested-With": "XMLHttpRequest" },
        signal: this.request.signal
      })
      if (!response.ok || response.redirected) return

      const options = await response.text()
      if (this.inputTarget.value === text) this.show(options)
    } catch {
      // Cancelled, or the network failed: there's nothing new to show.
    }
  }

  show(options) {
    this.listTarget.innerHTML = options
    this.expand(this.listTarget.childElementCount > 0)
  }

  close() {
    this.cancel()
    this.listTarget.replaceChildren()
    this.expand(false)
  }

  escape(event) {
    // Keep the typed text, which a search box would otherwise clear.
    if (!this.listTarget.hidden) event.preventDefault()
    this.close()
  }

  // Pressing on the list would take focus from the box, closing it before the click.
  keepFocus(event) {
    event.preventDefault()
  }

  choose({ target }) {
    const option = target.closest("[role=option]")
    if (option) this.pick(option)
  }

  pick(option) {
    const { latitude, longitude, place } = option.dataset
    this.close()
    this.dispatch("pick", { detail: { latitude: Number(latitude), longitude: Number(longitude), place } })
  }

  cancel() {
    clearTimeout(this.timer)
    this.request?.abort()
  }

  expand(open) {
    this.listTarget.hidden = !open
    this.inputTarget.setAttribute("aria-expanded", open)
  }
}
