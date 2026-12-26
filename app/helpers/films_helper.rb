module FilmsHelper
  FORMAT_LABELS = { "subtitled" => "Subtitled", "relaxed screening" => "Relaxed", "parent & baby" => "Parent & baby" }.freeze
  # In the order offered. nil is no filter.
  FILTER_LABELS = { nil => "All showings", "premium" => "Premium screens", "subtitled" => "Subtitled", "audio_described" => "Audio described" }.freeze

  # Said after the day the times are for.
  FILTER_NOTES = { "premium" => "premium screens only", "subtitled" => "subtitled only", "audio_described" => "audio described only" }.freeze

  # A showing format as shown to people. Formats not listed are shown as they are.
  def format_label(format)
    return audio_described_label if format == "audio described"

    FORMAT_LABELS.fetch(format, format)
  end

  # "today", or the day as "Wednesday 2 June".
  def day_phrase(day) = day == Date.current ? "today" : day.strftime("%A %-d %B")

  # What a film's times cover: the day, and the filter if there's one.
  def times_heading(day, only) = [ "Times for #{day_phrase(day)}", FILTER_NOTES[only] ].compact.join(", ")

  # A square in the day row. The month is added on the 1st and after a gap.
  def day_label(day, after_gap:)
    return "Today" if day == Date.current

    day.strftime(after_gap || day.day == 1 ? "%a %-d %b" : "%a %-d")
  end

  # The wall for a day and filter. Today is left out of the address.
  def wall_path(day:, only:) = root_path(day: (day unless day == Date.current), only: only)

  # Why the wall is empty. With a filter there may be other showings, so it's named.
  def nothing_showing(day, only)
    today = day == Date.current
    at = "at your cinemas #{"on " unless today}#{day_phrase(day)}."
    return "No #{FILTER_LABELS[only].downcase.delete_suffix("s")} showings #{at}" if only

    "#{today ? "Nothing more" : "Nothing"} is showing #{at}"
  end

  # A film's poster, sized to suit the screen. Lazy ones load when scrolled near.
  # TMDB is not told which page it was for.
  def poster_tag(film, lazy:)
    srcset = Film::POSTER_WIDTHS.map { |width| "#{film.poster_url(width)} #{width}w" }.join(", ")
    tag.img(src: film.poster_url(342), srcset: srcset, sizes: "(max-width: 40em) 45vw, 11rem", width: 342, height: 513,
            alt: "", referrerpolicy: "no-referrer", loading: ("lazy" if lazy))
  end

  # A listing's first and last start times in London, or the one time.
  def time_range(listing)
    [ listing.first_at, listing.last_at ].map { |time| time.in_time_zone.strftime("%H:%M") }.uniq.join(" to ")
  end

  private

  def audio_described_label
    safe_join([ tag.span("AD", aria: { hidden: true }), tag.span("Audio described", class: "visually-hidden") ])
  end
end
