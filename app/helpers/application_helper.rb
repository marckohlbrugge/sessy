module ApplicationHelper
  # Sets the browser tab title; the layout appends the app name.
  def page_title(*parts)
    content_for :title, parts.compact_blank.join(" · ")
  end

  def mcp_endpoint_url
    host = Rails.configuration.x.api_host
    host.present? ? "https://#{host}/mcp" : "#{request.base_url}/mcp"
  end

  def show_auth_warning?
    return false if Sessy.saas?

    !Rails.env.local? &&
      ENV["HTTP_AUTH_USERNAME"].blank? &&
      ENV["HTTP_AUTH_PASSWORD"].blank? &&
      ENV["DISABLE_AUTH_WARNING"].blank?
  end

  def update_check_status
    @update_check_status ||= UpdateCheck.current
  end

  def show_update_banner?
    update_check_status&.outdated?
  end

  # Counts that fit a narrow column: 1,284 stays whole, 12,940 becomes 12.9K.
  def compact_number(number)
    return number_with_delimiter(number) if number < 10_000

    number_to_human(number, units: { thousand: "K", million: "M", billion: "B" }, format: "%n%u", precision: 3, significant: true)
  end

  # A copy-to-clipboard button for the text in `value`.
  def copy_button(value, label: "Copy", **options)
    tag.span(data: { controller: "clipboard" }, class: "inline-flex") do
      safe_join([
        tag.button(type: "button", data: { action: "clipboard#copy" }, "aria-label": label, title: label,
          class: class_names("btn btn-ghost btn-icon", options[:class])) do
          safe_join([
            icon("clipboard", data: { clipboard_target: "icon" }),
            icon("check", data: { clipboard_target: "checkmark" }, hidden: true)
          ])
        end,
        tag.textarea(value, data: { clipboard_target: "source" }, hidden: true, readonly: true, "aria-hidden": true, tabindex: -1)
      ])
    end
  end
end
