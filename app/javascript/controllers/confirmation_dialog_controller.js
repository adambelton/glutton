import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["dialog"]
  static values = { autoOpen: Boolean }

  dialogTargetConnected(dialog) {
    dialog.addEventListener("close", this.resetOnClose)
  }

  dialogTargetDisconnected(dialog) {
    dialog.removeEventListener("close", this.resetOnClose)
  }

  connect() {
    if (this.autoOpenValue) {
      this.open()
      this.autoOpenValue = false
    }
  }

  open() {
    this.dialogTarget.showModal()
  }

  close(event) {
    const dialog = this.dialogTarget
    if (!dialog.open) return

    dialog.close()
    if (event?.type === "turbo:before-cache") this.resetForms(dialog)
  }

  resetOnClose = (event) => {
    if (!event.currentTarget.open) this.resetForms(event.currentTarget)
  }

  resetForms(dialog) {
    for (const form of dialog.querySelectorAll("form")) {
      form.reset()
      form.dispatchEvent(new Event("change", { bubbles: true }))
    }
  }
}
