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
    // What was highlighted answers older text, so Enter mustn't choose it.
    this.highlight(null)
    const text = this.inputTarget.value
    if (text.trim().length < SHORTEST) return this.close()

    this.timer = setTimeout(() => this.suggest(text), WAIT)
  }

  async suggest(text) {
    this.request = new AbortController()
    const { signal } = this.request
    let options = ""
    try {
      const response = await fetch(`${this.urlValue}?${new URLSearchParams({ q: text })}`, {
        // Marked as from a script, which nothing depends on: places need no account.
        headers: { "X-Requested-With": "XMLHttpRequest" },
        signal
      })
      if (response.ok && !response.redirected) options = await response.text()
    } catch {
      // Cancelled, or the network failed.
    }
    // A failed request shows no suggestions; a cancelled one changes nothing.
    if (!signal.aborted && this.inputTarget.value === text) this.show(options)
  }

  show(options) {
    this.highlight(null)
    this.listTarget.innerHTML = options
    this.expand(this.listTarget.childElementCount > 0)
  }

  close() {
    this.cancel()
    this.highlight(null)
    this.listTarget.replaceChildren()
    this.expand(false)
  }

  escape(event) {
    // Keep the typed text, which a search box would otherwise clear.
    if (!this.listTarget.hidden) event.preventDefault()
    this.close()
  }

  next(event) {
    this.move(event, 1)
  }

  previous(event) {
    this.move(event, -1)
  }

  // Highlights the option a step away, going round at either end.
  move(event, step) {
    if (this.listTarget.hidden) return

    // The arrows would otherwise move the cursor in the box.
    event.preventDefault()
    const options = [...this.listTarget.children]
    let index = options.indexOf(this.highlighted)
    // With nothing highlighted, down starts at the top and up at the bottom.
    if (index < 0 && step < 0) index = 0
    this.highlight(options[(index + step + options.length) % options.length])
  }

  // With nothing highlighted, Enter submits the form as usual.
  enter(event) {
    if (!this.highlighted) return

    event.preventDefault()
    this.pick(this.highlighted)
  }

  get highlighted() {
    return this.listTarget.querySelector("[aria-selected=true]")
  }

  highlight(option) {
    this.highlighted?.setAttribute("aria-selected", "false")
    if (!option) return this.inputTarget.removeAttribute("aria-activedescendant")

    option.setAttribute("aria-selected", "true")
    this.inputTarget.setAttribute("aria-activedescendant", option.id)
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
