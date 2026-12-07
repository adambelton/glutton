import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["toggle"]
  static values = { expanded: Boolean }

  connect() {
    this.element.dataset.sidebarDrawerReady = ""
  }

  disconnect() {
    delete this.element.dataset.sidebarDrawerReady
  }

  toggle() {
    this.expandedValue = !this.expandedValue
  }

  close() {
    this.expandedValue = false
  }

  dismissOutside(event) {
    if (this.expandedValue && !this.element.contains(event.target)) this.close()
  }

  dismissWithKeyboard() {
    if (!this.expandedValue) return

    this.close()
    this.toggleTarget.focus()
  }

  expandedValueChanged() {
    this.sync()
  }

  sync() {
    for (const toggle of this.toggleTargets) this.toggleTargetConnected(toggle)
  }

  toggleTargetConnected(toggle) {
    toggle.setAttribute("aria-expanded", String(this.expandedValue))
  }
}
