import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["dialog", "player"]
  static values = { source: String }

  open() {
    this.dialogTarget.showModal()
    this.playerTarget.src = this.sourceValue
  }

  close() {
    this.dialogTarget.close()
    this.unload()
  }

  unload() {
    if (!this.dialogTarget.open) this.playerTarget.removeAttribute("src")
  }
}
