module FilmsHelper
  FORMAT_LABELS = { "subtitled" => "Subtitled", "relaxed screening" => "Relaxed", "parent & baby" => "Parent & baby",
                    "audio described" => "Audio described" }.freeze
  # In the order offered.
  FILTER_LABELS = { "premium" => "Premium screens", "subtitled" => "Subtitled", "audio_described" => "Audio described",
                    "re_release" => "Re-releases" }.freeze

  # Said after the day the times are for.
  FILTER_NOTES = { "premium" => "premium screens", "subtitled" => "subtitled", "audio_described" => "audio described",
                   "re_release" => "re-releases" }.freeze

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

  # What a film's times cover: the day, and any filters.
  def times_heading(day, only) = with_filter_notes("Times for #{day_phrase(day)}", only)

  # The same where the day stands alone: "Today" or "Wednesday 2 June".
  def day_heading(day, only) = with_filter_notes(day_phrase(day).upcase_first, only)

  # A square in the day row. The month is added on the 1st and after a gap.
  def day_label(day, after_gap:)
    return "Today" if day == Date.current

    day.strftime(after_gap || day.day == 1 ? "%a %-d %b" : "%a %-d")
  end

  # The wall for a day and filters. Today is left out of the address.
  def wall_path(day:, only:) = root_path(day: (day unless day == Date.current), only: only_param(only))

  # The filters as the address has them, or nil to leave them out of it.
  def only_param(only) = only.join(",").presence

  # The filters chosen once this one's link is followed: added, or taken off.
  def toggled_filters(only, filter)
    only.include?(filter) ? only - [ filter ] : FilmsShowingQuery::FILTERS & [ *only, filter ]
  end

  # Whether a film has nothing on in the next 7 days, today included.
  def far_off?(listing) = listing.first_at.to_date >= Date.current + 7

  # Why the wall is empty, on a day or, with none, on any. With filters there may be
  # other showings, so they're named.
  def nothing_showing(day, only)
    today = day == Date.current
    at = "at your cinemas"
    at += " #{"on " unless today}#{day_phrase(day)}" if day
    return "Nothing #{at} matches #{FILTER_LABELS.values_at(*only).to_sentence}." if only.any?

    "#{today ? "Nothing more" : "Nothing"} is showing #{at}."
  end

  # A film's poster, sized to suit the screen. Lazy ones load when scrolled near.
  # TMDB is not told which page it was for.
  def poster_tag(film, lazy:)
    srcset = Film::POSTER_WIDTHS.map { |width| "#{film.poster_url(width)} #{width}w" }.join(", ")
    tag.img(src: film.poster_url(342), srcset: srcset, sizes: "(max-width: 40em) 45vw, 11rem", width: 342, height: 513,
            alt: "", referrerpolicy: "no-referrer", loading: ("lazy" if lazy))
  end

  private

  def with_filter_notes(text, only)
    notes = "#{FILTER_NOTES.values_at(*only).to_sentence} only" if only.any?
    [ text, notes ].compact.join(", ")
  end

  def audio_described_label
    safe_join([ tag.span("AD", aria: { hidden: true }), tag.span(format_name("audio described"), class: "visually-hidden") ])
  end
end
