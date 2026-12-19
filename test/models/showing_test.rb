require "test_helper"

class ShowingTest < ActiveSupport::TestCase
  test "release, cinema and starts_at are required" do
    showing = Showing.new
    assert_not showing.valid?
    assert_includes showing.errors[:release], "must exist"
    assert_includes showing.errors[:cinema], "must exist"
    assert_includes showing.errors[:starts_at], "can't be blank"
  end

  test "the builder uses the parents it is given" do
    release = create_release
    cinema = create_cinema
    assert_no_difference [ "Release.count", "Cinema.count" ] do
      showing = create_showing(release: release, cinema: cinema)
      assert_equal [ release, cinema ], [ showing.release, showing.cinema ]
    end
  end

  test "a nil screen_name is saved as an empty string" do
    showing = create_showing(screen_name: nil)
    assert_equal "", showing.reload.screen_name
  end

  test "formats default to an empty list and survive a reload" do
    assert_equal [], create_showing.reload.formats
    assert_equal %w[35mm Subtitled], create_showing(formats: %w[35mm Subtitled]).reload.formats
  end

  test "the database rejects a duplicate showing" do
    original = create_showing(screen_name: "Screen 1")
    duplicate = Showing.new(original.attributes.slice("release_id", "cinema_id", "starts_at", "screen_name"))
    assert_raises(ActiveRecord::RecordNotUnique) { duplicate.save!(validate: false) }
  end

  test "the database rejects a duplicate with no screen name" do
    original = create_showing
    duplicate = Showing.new(original.attributes.slice("release_id", "cinema_id", "starts_at"))
    assert_raises(ActiveRecord::RecordNotUnique) { duplicate.save!(validate: false) }
  end

  test "the same time on another screen is allowed" do
    original = create_showing(screen_name: "Screen 1")
    assert create_showing(release: original.release, cinema: original.cinema, starts_at: original.starts_at, screen_name: "Screen 2")
  end

  test "live excludes withdrawn showings" do
    live = create_showing
    withdrawn = create_showing(withdrawn_at: Time.current)
    assert_includes Showing.live, live
    assert_not_includes Showing.live, withdrawn
  end

  test "upcoming is after now" do
    future = create_showing(starts_at: 1.hour.from_now)
    past = create_showing(starts_at: 1.hour.ago)
    assert_includes Showing.upcoming, future
    assert_not_includes Showing.upcoming, past
  end

  test "deleting a cinema deletes its showings" do
    showing = create_showing
    showing.cinema.destroy
    assert_not Showing.exists?(showing.id)
  end

  test "the database deletes showings when a cinema is deleted without callbacks" do
    showing = create_showing
    showing.cinema.delete
    assert_not Showing.exists?(showing.id)
  end

  test "deleting a release deletes its showings" do
    showing = create_showing
    showing.release.destroy
    assert_not Showing.exists?(showing.id)
  end

  test "the database deletes showings when a release is deleted without callbacks" do
    showing = create_showing
    showing.release.delete
    assert_not Showing.exists?(showing.id)
  end

  test "deleting a scrape run keeps its showings" do
    run = create_scrape_run
    showing = create_showing(scrape_run: run)
    run.destroy
    assert_nil showing.reload.scrape_run_id
  end

  test "the database keeps showings when a scrape run is deleted without callbacks" do
    run = create_scrape_run
    showing = create_showing(scrape_run: run)
    run.delete
    assert_nil showing.reload.scrape_run_id
  end
end
