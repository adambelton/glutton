import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["panel", "controls", "position", "dot"]
  static values = { positionTemplate: String }

  connect() {
    this.index = 0
    this.mobile = window.matchMedia("(max-width: 650px)")
    this.resize = () => this.show()
    this.mobile.addEventListener("change", this.resize)
    this.show()
  }

  disconnect() {
    this.mobile.removeEventListener("change", this.resize)
  }

  select(event) {
    this.index = Number(event.currentTarget.dataset.index)
    this.show()
  }

  show() {
    const index = this.mobile.matches ? 0 : this.index
    const activePanel = this.panelTargets[index]
    this.controlsTarget.hidden = this.mobile.matches || this.panelTargets.length < 2
    this.panelTargets.forEach(panel => { panel.hidden = panel !== activePanel })
    this.dotTargets.forEach((dot, dotIndex) => {
      if (dotIndex === index) dot.setAttribute("aria-current", "true")
      else dot.removeAttribute("aria-current")
    })
    this.positionTarget.textContent = this.positionTemplateValue.replace("%{position}", String(index + 1))
    this.dispatch("change", { detail: { activePanel } })
  }
}
