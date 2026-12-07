import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { url: String }

  connect() {
    this.schedule()
  }

  disconnect() {
    window.clearTimeout(this.timer)
  }

  beforeRender(event) {
    this.activityScrollTop = this.element.querySelector(".rating-activity-scroll")?.scrollTop
    const dialog = this.openConfirmation()
    if (!dialog) return

    // A response already in flight must leave the original action available.
    event.preventDefault()
    dialog.addEventListener("close", event.detail.resume, { once: true })
  }

  frameLoaded() {
    const activity = this.element.querySelector(".rating-activity-scroll")
    if (activity && this.activityScrollTop !== undefined) {
      activity.scrollTop = this.activityScrollTop
    }
    this.activityScrollTop = undefined
    this.schedule()
  }

  schedule() {
    window.clearTimeout(this.timer)
    const updating = this.element.querySelector("[data-rating-feedback-updating]")
    this.timer = window.setTimeout(() => this.refresh(), updating ? 3000 : 15000)
  }

  refresh() {
    this.schedule()
    const frame = this.element
    const active = document.activeElement
    const editingActivity = frame.contains(active) && !active.matches('[data-sidebar-drawer-target~="toggle"]')
    if (document.hidden || frame.hasAttribute("busy") || editingActivity || this.openConfirmation()) return

    if (frame.src) frame.reload()
    else frame.src = this.urlValue
  }

  openConfirmation() {
    return document.querySelector("#film-action-confirmation[open]")
  }
}
