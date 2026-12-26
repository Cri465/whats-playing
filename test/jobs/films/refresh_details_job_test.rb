require "test_helper"

class Films::RefreshDetailsJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @film = films(:hamlet)
    @film.update!(poster_path: "/old.jpg", synopsis: "Ours", tmdb_checked_at: 31.days.ago)
  end

  def hamlet(**attrs)
    tmdb_movie(id: 10549, title: "William Shakespeare's Hamlet", year: 1997, runtime: 242,
      certificate: "PG", poster_path: "/new.jpg", **attrs)
  end

  def fake(movie = hamlet) = FakeTmdb.new(movies: { movie.id => movie })

  def details = @film.reload.values_at(:title, :year, :runtime_minutes, :certificate, :synopsis, :poster_path)

  test "runs on the within_1_day queue" do
    assert_equal "within_1_day", Films::RefreshDetailsJob.queue_name
  end

  test "saves what TMDB now says, keeping our values where it has none" do
    with_tmdb(fake) { Films::RefreshDetailsJob.perform_now(@film) }

    assert_equal [ "William Shakespeare's Hamlet", 1997, 242, "PG", "Ours", "/new.jpg" ], details
    assert_equal "10549", @film.tmdb_id
    assert_in_delta Time.current, @film.tmdb_checked_at, 1.minute
  end

  test "never merges into a film with the same title and year" do
    other = Film.create!(title: "William Shakespeare's Hamlet", year: 1997)

    with_tmdb(fake) { Films::RefreshDetailsJob.perform_now(@film) }

    assert Film.exists?(other.id)
    assert Film.exists?(@film.id)
  end

  test "does nothing for an unverified film" do
    client = fake
    with_tmdb(client) { Films::RefreshDetailsJob.perform_now(films(:vertigo)) }

    assert_empty client.calls
    assert_nil films(:vertigo).reload.tmdb_checked_at
  end

  test "retries on TMDB errors, leaving the film alone" do
    client = fake
    client.fail_with(Tmdb::Error)
    before = @film.reload.attributes

    with_tmdb(client) do
      assert_enqueued_with(job: Films::RefreshDetailsJob, args: [ @film ]) { Films::RefreshDetailsJob.perform_now(@film) }
    end

    assert_equal before, @film.reload.attributes
  end

  test "discards without a token, leaving the film alone" do
    before = @film.reload.attributes

    with_tmdb(nil) do
      assert_nothing_raised { Films::RefreshDetailsJob.perform_now(@film) }
    end

    assert_no_enqueued_jobs
    assert_equal before, @film.reload.attributes
  end

  test "does nothing for a film deleted since it was queued" do
    client = fake
    with_tmdb(client) do
      Films::RefreshDetailsJob.perform_later(@film)
      @film.destroy!
      assert_nothing_raised { perform_enqueued_jobs }
    end
    assert_empty client.calls
  end
end
