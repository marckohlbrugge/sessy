import { Controller } from "@hotwired/stimulus"

// Remembers the list the user is looking at, filters and all, so the page of
// an email opened from it can link back to exactly that list.
export default class extends Controller {
  connect() {
    sessionStorage.setItem("sessy:last-list", location.pathname + location.search)
  }
}
