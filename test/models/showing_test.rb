require "test_helper"

class ShowingTest < ActiveSupport::TestCase
  setup do
    @cinema = create_cinema
    @release = create_release
  end

  test "requires a release, cinema and start time" do
    showing = Showing.new

    assert_not showing.valid?
    assert_includes showing.errors.attribute_names, :release
    assert_includes showing.errors.attribute_names, :cinema
    assert_includes showing.errors.attribute_names, :starts_at
  end

  test "screen_name defaults to an empty string rather than null" do
    # Review Focus 2: NULL would defeat the unique index.
    showing = create_showing(screen_name: nil)

    assert_equal "", showing.reload.screen_name
  end

  test "formats defaults to an empty array" do
    assert_equal [], create_showing.formats
  end

  test "formats round-trips an array of strings" do
    showing = create_showing(formats: [ "70mm", "Q&A" ])

    assert_equal [ "70mm", "Q&A" ], showing.reload.formats
  end

  test "the database rejects a duplicate screening" do
    attributes = { release: @release, cinema: @cinema,
                   starts_at: Time.utc(2026, 10, 3, 19, 30), screen_name: "" }
    Showing.create!(**attributes)

    assert_raises(ActiveRecord::RecordNotUnique) do
      Showing.new(**attributes).save!(validate: false)
    end
  end

  test "two screens at the same time in one cinema are distinct" do
    base = { release: @release, cinema: @cinema, starts_at: Time.utc(2026, 10, 3, 19, 30) }

    assert Showing.create!(**base, screen_name: "Screen 1").persisted?
    assert Showing.create!(**base, screen_name: "Screen 2").persisted?
  end

  test "live and withdrawn scopes partition showings" do
    live = create_showing(starts_at: Time.utc(2026, 10, 3, 19, 30))
    gone = create_showing(starts_at: Time.utc(2026, 10, 4, 19, 30),
                          withdrawn_at: Time.current)

    assert_equal [ live ], Showing.live.to_a
    assert_equal [ gone ], Showing.withdrawn.to_a
  end

  test "between returns showings inside an inclusive date range" do
    inside = create_showing(starts_at: Time.utc(2026, 10, 5, 19, 30))
    create_showing(starts_at: Time.utc(2026, 10, 1, 19, 30))
    create_showing(starts_at: Time.utc(2026, 10, 30, 19, 30))

    found = Showing.between(Date.new(2026, 10, 3), Date.new(2026, 10, 9))

    assert_equal [ inside ], found.to_a
  end

  test "between includes the last moment of the final day" do
    late = create_showing(starts_at: Time.utc(2026, 10, 9, 23, 55))

    assert_includes Showing.between(Date.new(2026, 10, 3), Date.new(2026, 10, 9)), late
  end

  test "destroying a release destroys its showings" do
    create_showing

    assert_difference -> { Showing.count }, -1 do
      @release.destroy!
    end
  end
end
