import { Controller } from "@hotwired/stimulus"

// Points a "back" link at the list the user came from (see remember-list)
// when that list is one this link may return to: its own href with other
// filters, or the search across sources. Without one, the href stays as is.
export default class extends Controller {
  static values = { searchPath: String, searchLabel: String }
  static targets = [ "label" ]

  connect() {
    const last = sessionStorage.getItem("sessy:last-list")
    if (!last) return

    const path = last.split("?")[0]
    if (path === new URL(this.element.href).pathname) {
      this.element.href = last
    } else if (path === this.searchPathValue) {
      this.element.href = last
      this.labelTarget.textContent = this.searchLabelValue
    }
  }
}
