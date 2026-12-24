module IconsHelper
  ICONS_PATH = Rails.root.join("app/assets/images/icons")
  ICON_BODIES = Concurrent::Map.new

  # Inlines a Heroicons Micro (16px) icon from app/assets/images/icons so it
  # takes the surrounding text color. Icons are decoration: the label next to
  # them, or the aria-label of the button around them, says what they mean.
  def icon(name, **options)
    tag.svg(icon_body(name), viewBox: "0 0 16 16", "aria-hidden": true,
      class: class_names("size-4 shrink-0 fill-current", options.delete(:class)), **options)
  end

  private

  def icon_body(name)
    ICON_BODIES.compute_if_absent(name.to_s) do
      ICONS_PATH.join("#{name}.svg").read[%r{<svg[^>]*>(.*)</svg>}m, 1].strip.html_safe
    end
  end
end
