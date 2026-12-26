module FilmsHelper
  FORMAT_LABELS = { "subtitled" => "Subtitled", "relaxed screening" => "Relaxed", "parent & baby" => "Parent & baby",
                    "audio described" => "Audio described" }.freeze
  # In the order offered. nil is no filter.
  FILTER_LABELS = { nil => "All showings", "premium" => "Premium screens", "subtitled" => "Subtitled", "audio_described" => "Audio described" }.freeze

  # Said after the day the times are for.
  FILTER_NOTES = { "premium" => "premium screens only", "subtitled" => "subtitled only", "audio_described" => "audio described only" }.freeze

  # What a film's tile and times are coloured. White on each is at least 4.5:1.
  TILE_COLOURS = %w[#1f3d36 #7a2e12 #8a5a00 #a3262a #1d5c3a #3b2a6b #26282c #5a1f3d #125a73 #4a3b18 #2a4d8f #0f5f58 #4d5a14 #5c3a24].freeze

  # Always the same one for a film, as a style for the element holding it.
  def tile_style(film) = "--tile: #{TILE_COLOURS[film.id % TILE_COLOURS.size]}"

  # A showing format as shown to people. Audio described is shortened to AD.
  def format_label(format)
    format == "audio described" ? audio_described_label : format_name(format)
  end

  # A showing format in full. Those not listed are given as they are.
  def format_name(format) = FORMAT_LABELS.fetch(format, format)

  # What a time's link does, for screen readers. It includes the time as shown, so
  # that voice control can find it.
  def booking_label(film, cinema, showing, time)
    [ "Book #{film.title} at #{cinema.name}", time, *showing.formats.map { |format| format_name(format) } ].join(", ")
  end

  # Most showings are audio described at some chains, so that one is kept quiet.
  def label_class(format) = class_names("label", "label--quiet": format == "audio described")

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
    safe_join([ tag.span("AD", aria: { hidden: true }), tag.span(format_name("audio described"), class: "visually-hidden") ])
  end
end
