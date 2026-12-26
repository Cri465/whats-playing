import { Controller } from "@hotwired/stimulus"

// How many films' times are loaded ahead at once.
const AT_ONCE = 2

// Opens a film's times in a row under its poster, one film at a time. Without it
// a poster is a plain link to the film's own page. Times for posters on screen are
// loaded ahead of the click, once the page has finished loading.
export default class extends Controller {
  static targets = ["link"]

  initialize() {
    // Frames waiting for a reply, and the one whose poster was clicked last.
    this.loading = new Set()
    this.chosen = null
    // Frames to load ahead, in the order their posters came on screen.
    this.queue = []
  }

  connect() {
    // A preview is about to be replaced, and Turbo loads nothing in it.
    if (document.documentElement.hasAttribute("data-turbo-preview")) return
    if (document.readyState === "complete") this.watch()
  }

  disconnect() {
    this.leave()
  }

  linkTargetConnected(link) {
    link.setAttribute("aria-expanded", "false")
  }

  // Also called when the window has loaded.
  watch() {
    if (this.observer || navigator.connection?.saveData) return

    this.observer = new IntersectionObserver((entries) => this.seen(entries))
    this.linkTargets.forEach((link) => this.observer.observe(link))
  }

  seen(entries) {
    entries.filter((entry) => entry.isIntersecting).forEach(({ target }) => {
      this.observer.unobserve(target)
      this.queue.push(this.frameFor(target))
    })
    this.loadAhead()
  }

  loadAhead() {
    while (this.loading.size < AT_ONCE && this.queue.length > 0) this.load(this.queue.shift())
  }

  choose(event) {
    // Leave these to the browser: a new tab, a new window or a download.
    if (event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return

    event.preventDefault()
    const link = event.currentTarget
    const frame = this.frameFor(link)
    if (this.isOpen(frame)) return this.shut()

    // Shutting a panel above moves this poster up, which not every browser makes up for.
    const { top } = link.getBoundingClientRect()
    this.shut()
    window.scrollBy(0, link.getBoundingClientRect().top - top)
    this.chosen = frame
    if (this.isLoaded(frame)) this.open(frame)
    else this.load(frame) // At once, ahead of any queued.
  }

  close() {
    const link = this.linkFor(this.chosen)
    this.shut()
    link.focus()
  }

  async load(frame) {
    if (this.loading.has(frame) || this.isLoaded(frame)) return

    this.loading.add(frame)
    frame.src = this.linkFor(frame).href
    await frame.loaded
    // Leaving the page gave up on it.
    if (!this.loading.delete(frame)) return

    // Without its address a failed frame is as it was, so a click tries again.
    if (!this.isLoaded(frame)) frame.removeAttribute("src")
    this.loadAhead()
    if (frame !== this.chosen) return

    if (this.isLoaded(frame)) this.open(frame)
    else this.shut()
  }

  // The reply wasn't a film's times: usually the sign-in page, which only a
  // click may lead to.
  missing(event) {
    event.preventDefault()
    const { response, visit } = event.detail
    if (event.target === this.chosen) visit(response)
  }

  open(frame) {
    frame.parentElement.hidden = false
    this.linkFor(frame).setAttribute("aria-expanded", "true")
  }

  shut() {
    if (!this.chosen) return

    this.chosen.parentElement.hidden = true
    this.linkFor(this.chosen).setAttribute("aria-expanded", "false")
    this.chosen = null
  }

  // Turbo keeps a copy of the page for going back to, which should have nothing
  // open or half loaded.
  leave() {
    this.observer?.disconnect()
    this.observer = null
    this.queue = []
    this.shut()
    this.loading.forEach((frame) => frame.removeAttribute("src"))
    this.loading.clear()
  }

  isOpen(frame) {
    return !frame.parentElement.hidden
  }

  // A frame is empty until its times arrive.
  isLoaded(frame) {
    return frame.childElementCount > 0
  }

  frameFor(link) {
    return document.getElementById(link.getAttribute("aria-controls"))
  }

  linkFor(frame) {
    return this.linkTargets.find((link) => link.getAttribute("aria-controls") === frame.id)
  }
}
