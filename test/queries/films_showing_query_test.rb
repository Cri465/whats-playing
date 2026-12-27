require "test_helper"

class FilmsShowingQueryTest < ActiveSupport::TestCase
  NOW = Time.zone.local(2027, 3, 1, 12)
  DAY = Date.new(2027, 3, 2)

  setup do
    travel_to NOW
    # The fixture showing's time depends on when the fixtures were loaded.
    Showing.delete_all
    @hull, @leeds, @soho = cinemas(:vue_hull, :vue_leeds, :curzon_soho)
    @alien, @hamlet, @vertigo = films(:alien, :hamlet, :vertigo)
  end

  def query(cinemas: Cinema.where(id: [ @hull, @leeds, @soho ]), day: DAY, only: [])
    FilmsShowingQuery.new(cinemas: cinemas, day: day, only: only)
  end

  def release(film) = film.releases.first || film.releases.create!(kind: "re_release", starts_on: DAY)

  def show(film = @alien, cinema: @hull, at: Time.zone.local(2027, 3, 2, 18), **attrs)
    Showing.create!(release: release(film), cinema: cinema, starts_at: at, **attrs)
  end

  def listed(**options) = query(**options).films.map(&:film)

  def queries(&)
    found = []
    record = ->(*, payload) { found << payload[:sql] unless payload[:name] == "SCHEMA" }
    ActiveSupport::Notifications.subscribed(record, "sql.active_record", &)
    found.size
  end

  test "lists a film with its first start time" do
    show(cinema: @leeds, at: Time.zone.local(2027, 3, 2, 21))
    show(cinema: @hull, at: Time.zone.local(2027, 3, 2, 10))

    listing = query.films.sole

    assert_equal @alien, listing.film
    assert_equal Time.zone.local(2027, 3, 2, 10), listing.first_at
    assert_instance_of ActiveSupport::TimeWithZone, listing.first_at
  end

  test "gives only the cinemas given" do
    show(cinema: @hull)
    show(@hamlet, cinema: @leeds)

    assert_equal [ @alien ], listed(cinemas: Cinema.where(id: @hull))
  end

  test "takes a user's followed cinemas, and nothing followed gives nothing" do
    show
    users(:jo).follow(@hull)

    assert_equal [ @alien ], listed(cinemas: users(:jo).followed_cinemas)
    assert_empty listed(cinemas: users(:ada).followed_cinemas)
  end

  test "gives only the London day" do
    show(@vertigo, at: Time.zone.local(2027, 3, 1, 23, 59))
    show(@alien, at: Time.zone.local(2027, 3, 2, 23, 59))
    show(@hamlet, at: Time.zone.local(2027, 3, 3, 0, 0))

    assert_equal [ @alien ], listed
  end

  # The day the clocks go forward is 23 hours long, and the day they go back 25.
  test "gets the days the clocks change right" do
    { Date.new(2027, 3, 28) => [ Time.utc(2027, 3, 28, 0, 0), Time.utc(2027, 3, 28, 22, 59) ],
      Date.new(2027, 10, 31) => [ Time.utc(2027, 10, 30, 23, 0), Time.utc(2027, 10, 31, 23, 59) ] }.each do |day, (first, last)|
      Showing.delete_all
      late = show(at: last)
      early = show(at: first)
      show(@hamlet, at: first - 1.minute)
      show(@vertigo, at: last + 1.minute)

      chosen = query(day: day)
      listing = chosen.films.sole

      assert_equal [ @alien, first ], [ listing.film, listing.first_at ], day.to_s
      assert_equal({ @hull => [ early, late ] }, chosen.times(@alien), day.to_s)
    end
  end

  test "leaves out showings that have started, whatever the day" do
    show(@vertigo, at: NOW - 1.minute)
    show(@hamlet, at: NOW)
    show(@alien, at: NOW + 1.minute)

    assert_equal [ @alien ], listed(day: NOW.to_date)
    assert_empty listed(day: NOW.to_date - 1)
  end

  test "leaves out withdrawn showings, and inactive cinemas and chains" do
    show(@alien)
    show(@vertigo, withdrawn_at: NOW)
    show(@hamlet, cinema: @leeds)
    show(@hamlet, cinema: @soho)
    @leeds.update!(active: false)
    @soho.chain.update!(active: false)

    assert_equal [ @alien ], listed
  end

  test "two releases of one film are one listing" do
    show(at: Time.zone.local(2027, 3, 2, 10))
    preview = @alien.releases.create!(kind: "preview", starts_on: DAY)
    Showing.create!(release: preview, cinema: @hull, starts_at: Time.zone.local(2027, 3, 2, 20))

    assert_equal Time.zone.local(2027, 3, 2, 10), query.films.sole.first_at
  end

  test "most showings first, then by title" do
    show(@vertigo)
    show(@hamlet, at: Time.zone.local(2027, 3, 2, 12))
    show(@hamlet, at: Time.zone.local(2027, 3, 2, 14))
    show(@alien)

    assert_equal [ @hamlet, @alien, @vertigo ], listed
  end

  test "only: keeps the showings that match the filter" do
    show(@alien, premium_screen: true)
    show(@hamlet, formats: [ "subtitled" ])
    show(@vertigo, formats: [ "audio described" ])
    show(@vertigo, at: Time.zone.local(2027, 3, 2, 10))

    assert_equal [ "premium", "subtitled", "audio_described", "re_release" ], FilmsShowingQuery::FILTERS
    assert_equal [ @alien ], listed(only: [ "premium" ])
    assert_equal [ @hamlet ], listed(only: [ "subtitled" ])
    assert_equal [ @vertigo ], listed(only: [ "audio_described" ])
    assert_equal Time.zone.local(2027, 3, 2, 18), query(only: [ "audio_described" ]).films.sole.first_at
  end

  test "the re-release filter keeps only showings of a re-release" do
    wide = @alien.releases.create!(kind: "wide", starts_on: DAY)
    again = @alien.releases.create!(kind: "re_release", starts_on: DAY)
    Showing.create!(release: wide, cinema: @hull, starts_at: Time.zone.local(2027, 3, 2, 10))
    Showing.create!(release: wide, cinema: @hull, starts_at: Time.zone.local(2027, 3, 3, 10))
    Showing.create!(release: wide, cinema: @hull, starts_at: Time.zone.local(2027, 3, 2, 12), premium_screen: true)
    old = Showing.create!(release: again, cinema: @hull, starts_at: Time.zone.local(2027, 3, 2, 18))
    chosen = query(only: [ "re_release" ])

    listing = chosen.films.sole

    assert_equal old.starts_at, listing.first_at
    assert_equal({ @hull => [ old ] }, chosen.times(@alien))
    assert_equal [ DAY ], chosen.days
    assert_empty query(only: [ "premium", "re_release" ]).films
  end

  test "an unknown filter counts as none" do
    show(@alien)
    show(@hamlet, premium_screen: true)

    [ [], [ "nonsense" ], nil, "", "premium", { "premium" => 1 } ].each do |only|
      assert_equal [ @alien, @hamlet ], listed(only: only), only.inspect
    end
  end

  test "several filters keep only the showings that match them all" do
    at = ->(day, hour) { Time.zone.local(2027, 3, day, hour) }
    both = show(premium_screen: true, formats: [ "subtitled" ])
    show(at: at.(2, 10), premium_screen: true)
    show(at: at.(3, 18), formats: [ "subtitled" ])
    show(@hamlet, premium_screen: true)
    show(@hamlet, at: at.(2, 19), formats: [ "subtitled" ])
    chosen = query(only: [ "premium", "subtitled" ])

    listing = chosen.films.sole

    assert_equal [ @alien, both.starts_at ], [ listing.film, listing.first_at ]
    assert_equal({ @hull => [ both ] }, chosen.times(@alien))
    assert_equal [ DAY ], chosen.days
  end

  test "more showings take no more queries" do
    show(@alien)
    before = queries { query.films }
    50.times { |i| show([ @alien, @hamlet, @vertigo ][i % 3], cinema: [ @hull, @leeds, @soho ][i % 3], at: Time.zone.local(2027, 3, 2, 10) + i.minutes) }

    assert_equal before, queries { query.films }
    assert_equal 2, before
  end

  test "with no day, films covers every day still to come, each film once" do
    at = ->(month, day, hour) { Time.zone.local(2027, month, day, hour) }
    show(@vertigo, at: NOW - 1.minute)
    show(@alien, at: at.(3, 1, 18))
    show(@hamlet, at: at.(9, 4, 20))
    show(@hamlet, at: at.(3, 9, 18), premium_screen: true)

    assert_equal [ [ @hamlet, at.(3, 9, 18) ], [ @alien, at.(3, 1, 18) ] ], query(day: nil).films.map(&:to_h).map(&:values)
    assert_equal [ @hamlet ], listed(day: nil, only: [ "premium" ])
    assert_empty listed(day: nil, cinemas: Cinema.none)
  end

  test "available_filters gives those with a showing that also matches the ones chosen" do
    again = @alien.releases.create!(kind: "re_release", starts_on: DAY)
    wide = @hamlet.releases.create!(kind: "wide", starts_on: DAY)
    at = Time.zone.local(2027, 3, 2, 18)
    Showing.create!(release: wide, cinema: @hull, starts_at: at, premium_screen: true, formats: [ "IMAX", "subtitled" ])
    Showing.create!(release: wide, cinema: @hull, starts_at: at + 5.months, formats: [ "subtitled", "audio described" ])
    Showing.create!(release: again, cinema: @hull, starts_at: at + 1.day)

    { [] => FilmsShowingQuery::FILTERS,
      [ "premium" ] => [ "premium", "subtitled" ],
      [ "subtitled" ] => [ "premium", "subtitled", "audio_described" ],
      [ "audio_described" ] => [ "subtitled", "audio_described" ],
      [ "re_release" ] => [ "re_release" ],
      [ "premium", "audio_described" ] => [] }.each do |only, available|
      assert_equal available, query(day: nil, only: only).available_filters, only.inspect
    end
    assert_equal [ "premium", "subtitled" ], query.available_filters
  end

  test "available_filters leaves out showings that can't be seen, and takes one query" do
    wide = @alien.releases.create!(kind: "wide", starts_on: DAY)
    add = ->(cinema, **attrs) { Showing.create!(release: wide, cinema: cinema, starts_at: NOW + 1.hour, **attrs) }
    add.(@hull)
    add.(@leeds, premium_screen: true)
    add.(@hull, starts_at: NOW, formats: [ "subtitled" ])
    add.(@hull, screen_name: "2", withdrawn_at: NOW, formats: [ "audio described" ])
    hull = query(day: nil, cinemas: Cinema.where(id: @hull))

    assert_empty hull.available_filters
    assert_equal [ "premium" ], query(day: nil).available_filters
    assert_empty query(day: nil, cinemas: Cinema.none).available_filters
    assert_equal 1, queries { hull.available_filters }
  end

  test "times gives one film's showings by cinema, cinemas by name and showings by time" do
    preview = @alien.releases.create!(kind: "preview", starts_on: DAY)
    late = show(cinema: @hull, at: Time.zone.local(2027, 3, 2, 20))
    early = Showing.create!(release: preview, cinema: @hull, starts_at: Time.zone.local(2027, 3, 2, 10))
    leeds = show(cinema: @leeds)
    soho = show(cinema: @soho)
    show(@hamlet)

    times = query.times(@alien)

    assert_equal [ @soho, @hull, @leeds ], times.keys
    assert_equal [ [ soho ], [ early, late ], [ leeds ] ], times.values
    assert times.values.flatten.all? { |showing| showing.association(:release).loaded? }
  end

  test "times keeps to the day, the cinemas and showings that can still be seen" do
    seen = show
    show(at: Time.zone.local(2027, 3, 3, 0, 0))
    show(at: Time.zone.local(2027, 3, 2, 19), withdrawn_at: NOW)
    show(cinema: @leeds)
    show(cinema: @soho)
    @leeds.update!(active: false)
    @soho.chain.update!(active: false)
    show(cinema: cinemas(:odeon_hull))

    assert_equal({ @hull => [ seen ] }, query.times(@alien))

    travel_to seen.starts_at
    assert_empty query.times(@alien)
  end

  test "times keeps only the showings that match the filter" do
    premium = show(at: Time.zone.local(2027, 3, 2, 10), premium_screen: true)
    subtitled = show(at: Time.zone.local(2027, 3, 2, 11), formats: [ "subtitled" ])
    described = show(at: Time.zone.local(2027, 3, 2, 12), formats: [ "IMAX", "audio described" ])

    { "premium" => premium, "subtitled" => subtitled, "audio_described" => described }.each do |only, showing|
      assert_equal({ @hull => [ showing ] }, query(only: [ only ]).times(@alien), only)
    end
    assert_equal 3, query(only: [ "nonsense" ]).times(@alien)[@hull].size
  end

  test "more showings take no more queries for times" do
    show
    read = -> { query.times(@alien).each { |cinema, showings| [ cinema.name, showings.map { |showing| showing.release.kind } ] } }
    before = queries(&read)
    50.times { |i| show(cinema: [ @hull, @leeds, @soho ][i % 3], at: Time.zone.local(2027, 3, 2, 10) + i.minutes) }

    assert_equal before, queries(&read)
    assert_equal 3, before
  end

  test "days gives every London day from today with a showing, in order, whatever the day asked for" do
    show(at: Time.zone.local(2027, 9, 1, 18))
    show(at: Time.zone.local(2027, 3, 2, 23, 59))
    show(@hamlet, at: Time.zone.local(2027, 3, 2, 10))
    show(at: Time.zone.local(2027, 3, 3, 0, 0))
    show(at: NOW + 1.hour)

    expected = [ Date.new(2027, 3, 1), Date.new(2027, 3, 2), Date.new(2027, 3, 3), Date.new(2027, 9, 1) ]

    assert_equal expected, query.days
    assert_equal expected, query(day: Date.new(2030, 1, 1)).days
  end

  test "days gets the days the clocks change right" do
    [ Time.utc(2027, 3, 28, 22, 59), Time.utc(2027, 3, 28, 23, 0),
      Time.utc(2027, 10, 30, 23, 0), Time.utc(2027, 10, 31, 23, 59), Time.utc(2027, 11, 1, 0, 0) ].each { |at| show(at: at) }

    assert_equal [ [ 3, 28 ], [ 3, 29 ], [ 10, 31 ], [ 11, 1 ] ].map { |month, day| Date.new(2027, month, day) }, query.days
  end

  test "days leaves out showings that can't be seen" do
    at = ->(day) { Time.zone.local(2027, 3, day, 18) }
    show(at: NOW - 1.minute)
    show(at: at.(2))
    show(at: at.(3), withdrawn_at: NOW)
    show(cinema: @leeds, at: at.(4))
    show(cinema: @soho, at: at.(5))
    show(cinema: cinemas(:odeon_hull), at: at.(6))
    @leeds.update!(active: false)
    @soho.chain.update!(active: false)

    assert_equal [ Date.new(2027, 3, 2) ], query.days
    assert_empty query(cinemas: Cinema.none).days
  end

  test "days keeps only the showings that match the filter" do
    show(at: Time.zone.local(2027, 3, 2, 18), premium_screen: true)
    show(at: Time.zone.local(2027, 3, 3, 18), formats: [ "subtitled" ])
    show(at: Time.zone.local(2027, 3, 4, 18), formats: [ "audio described" ])

    { "premium" => 2, "subtitled" => 3, "audio_described" => 4 }.each do |only, day|
      assert_equal [ Date.new(2027, 3, day) ], query(only: [ only ]).days, only
    end
    assert_equal 3, query(only: [ "nonsense" ]).days.size
  end

  test "days keeps to one film when given one, whichever its release, and to the filter" do
    preview = @alien.releases.create!(kind: "preview", starts_on: DAY)
    show(at: Time.zone.local(2027, 3, 4, 18), formats: [ "subtitled" ])
    Showing.create!(release: preview, cinema: @hull, starts_at: Time.zone.local(2027, 3, 2, 18))
    show(@hamlet, at: Time.zone.local(2027, 3, 3, 18), formats: [ "subtitled" ])

    assert_equal [ Date.new(2027, 3, 2), Date.new(2027, 3, 4) ], query.days(@alien)
    assert_equal [ Date.new(2027, 3, 4) ], query(only: [ "subtitled" ]).days(@alien)
    assert_empty query.days(@vertigo)
  end

  test "days takes one query, however many showings there are" do
    show
    before = queries { query.days }
    50.times { |i| show(at: Time.zone.local(2027, 3, 2, 10) + i.days) }

    assert_equal before, queries { query.days }
    assert_equal 1, before
    assert_equal 1, queries { query.days(@alien) }
  end
end
