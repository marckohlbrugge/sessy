import { Controller } from "@hotwired/stimulus"

// Removes a confirmation message after it has had time to be read. The clock
// stops while the pointer or keyboard focus is on it.
export default class extends Controller {
  static values = { lifetime: { type: Number, default: 4000 } }

  connect() {
    this.resume()
  }

  disconnect() {
    this.pause()
  }

  pause() {
    clearTimeout(this.timer)
  }

  resume() {
    this.pause()
    this.timer = setTimeout(() => this.dismiss(), this.lifetimeValue)
  }

  dismiss() {
    this.pause()
    this.element.parentElement.remove()
  }
}
