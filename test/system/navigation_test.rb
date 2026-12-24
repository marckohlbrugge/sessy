require "application_system_test_case"

class NavigationTest < ApplicationSystemTestCase
  test "the header search finds a recipient in any source, opens the email and leads back to the results" do
    visit root_path

    fill_in "global-search", with: "john@example.com"
    find("#global-search").send_keys(:enter)

    assert_selector "h1", text: "Search all sources"
    assert_selector "[data-event-row]", count: 1
    find("[data-event-row]").click

    assert_selector "h1", text: "Weekly Startup Digest"
    click_link "Search results"

    assert_current_path search_path(q: "john@example.com")
  end

  test "slash focuses the list filter, and the search shortcut works even while typing" do
    visit source_events_path(sources(:betalist))

    find("body").send_keys("/")
    assert_equal "query", page.evaluate_script("document.activeElement.id")

    find("#query").send_keys([ :control, "k" ])
    assert_equal "global-search", page.evaluate_script("document.activeElement.id")
  end

  test "the source switcher opens the same page of another source" do
    visit source_events_path(sources(:betalist))

    find("button[aria-label='Switch source, current: BetaList']").click
    within("[role=menu][aria-label=Sources]") { click_link "WIP" }

    assert_current_path source_events_path(sources(:wip))
    assert_text "alex@example.com"
  end

  test "an email opened from a filtered list links back to that list" do
    visit source_events_path(sources(:betalist), event_types: [ "delivery" ])

    find("[data-event-row]").click
    assert_selector "h1", text: "Welcome to BetaList"
    find("a[data-controller='back-link']", text: "Activity").click

    assert_current_path source_events_path(sources(:betalist), event_types: [ "delivery" ])
  end

  test "saving settings confirms with a toast that can be dismissed" do
    visit edit_source_path(sources(:betalist))

    click_button "Save changes"
    assert_selector "[role=status]", text: "Changes saved."

    find("button[aria-label='Dismiss']").click
    assert_no_selector "[role=status]"
  end
end
