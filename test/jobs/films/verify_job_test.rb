require "test_helper"

class Films::VerifyJobTest < ActiveSupport::TestCase
  include EmptyDatabase
  include ActiveJob::TestHelper

  test "runs on the within_5_minutes queue" do
    assert_equal "within_5_minutes", Films::VerifyJob.queue_name
  end

  # Simulates losing the race for a tmdb id. Verify's own validation can't be slipped past
  # on one connection, and a holder made inside Verify's transaction would be rolled back with
  # it, so: after the film's validations pass (before_save) the unique index "fires" once, and
  # the holder appears once the failed transaction is gone, as another process's commit would.
  # Both are no-ops unless the one-shot Thread.current[:tmdb_race] holder callable is set.
  Film.before_save do
    if tmdb_id_changed? && Thread.current[:tmdb_race]
      raise ActiveRecord::RecordNotUnique, "duplicate key value violates unique constraint"
    end
  end

  module RaceHolder
    def call(*)
      super
    rescue ActiveRecord::RecordNotUnique
      hook = Thread.current[:tmdb_race]
      Thread.current[:tmdb_race] = nil
      hook&.call
      raise
    end
  end
  Films::Verify.singleton_class.prepend(RaceHolder)

  setup do
    @film = create_film(title: "Vertigo", year: 1958)
    clear_enqueued_jobs
  end

  def vertigo(**attrs) = tmdb_movie(id: 426, title: "Vertigo", year: 1958, runtime: 128, **attrs)

  def alike(id, year: 1958) = tmdb_movie(id: id, title: "Vertigo", year: year, runtime: 128, poster_path: "/p#{id}.jpg")

  test "verifies a clear match" do
    fake = FakeTmdb.new(searches: { "Vertigo" => [ vertigo ] })
    with_tmdb(fake) { Films::VerifyJob.perform_now(@film) }
    @film.reload
    assert_equal "426", @film.tmdb_id
    assert_not_nil @film.tmdb_checked_at
  end

  test "stores borderline candidates" do
    fake = FakeTmdb.new(searches: { "Vertigo" => [ alike(1), alike(2) ] })
    with_tmdb(fake) { Films::VerifyJob.perform_now(@film) }
    @film.reload
    assert_nil @film.tmdb_id
    assert_not_nil @film.tmdb_checked_at
    assert_equal %w[1 2], @film.candidates.pending.order(:tmdb_id).pluck(:tmdb_id)
    candidate = @film.candidates.find_by(tmdb_id: "1")
    assert_equal [ "Vertigo", 1958, 128, "/p1.jpg" ], candidate.values_at(:title, :year, :runtime_minutes, :poster_path)
  end

  test "replaces earlier pending candidates" do
    @film.candidates << FilmCandidate.from_movie(alike(9))
    fake = FakeTmdb.new(searches: { "Vertigo" => [ alike(1), alike(2) ] })
    with_tmdb(fake) { Films::VerifyJob.perform_now(@film) }
    assert_equal %w[1 2], @film.candidates.pending.order(:tmdb_id).pluck(:tmdb_id)
  end

  test "lists nothing for a film whose candidates were rejected" do
    rejected = @film.candidates.create!(FilmCandidate.from_movie(alike(9)).attributes.slice("tmdb_id", "title", "year").merge("status" => "rejected"))
    fake = FakeTmdb.new(searches: { "Vertigo" => [ alike(1), alike(2) ] })
    with_tmdb(fake) { Films::VerifyJob.perform_now(@film) }
    assert_equal [ rejected ], @film.candidates.to_a
    assert_not_nil @film.reload.tmdb_checked_at
  end

  test "still verifies a clear match for a film whose candidates were rejected" do
    @film.candidates.create!(tmdb_id: "9", title: "Vertigo", status: "rejected")
    fake = FakeTmdb.new(searches: { "Vertigo" => [ vertigo ] })
    with_tmdb(fake) { Films::VerifyJob.perform_now(@film) }
    assert_equal "426", @film.reload.tmdb_id
  end

  test "leaves a film with no match unverified" do
    fake = FakeTmdb.new(searches: { "Vertigo" => [ tmdb_movie(id: 5, title: "Something Else", year: 2001, runtime: 90) ] })
    with_tmdb(fake) { Films::VerifyJob.perform_now(@film) }
    @film.reload
    assert_nil @film.tmdb_id
    assert_empty @film.candidates
    assert_not_nil @film.tmdb_checked_at
  end

  test "leaves a film with no results unverified" do
    with_tmdb(FakeTmdb.new) { Films::VerifyJob.perform_now(@film) }
    @film.reload
    assert_nil @film.tmdb_id
    assert_empty @film.candidates
    assert_not_nil @film.tmdb_checked_at
  end

  test "skips a verified film without calling TMDB" do
    verified = create_film(title: "Hamlet", year: 1996, tmdb_id: "10549")
    fake = FakeTmdb.new
    with_tmdb(fake) { Films::VerifyJob.perform_now(verified) }
    assert_empty fake.calls
  end

  test "does nothing for a film merged away" do
    film = create_film(title: "Alien", year: 1979)
    fake = FakeTmdb.new
    with_tmdb(fake) do
      film.destroy!
      assert_nothing_raised { perform_enqueued_jobs }
    end
    assert_empty fake.calls
  end

  test "retries on TMDB errors" do
    fake = FakeTmdb.new
    fake.fail_with(Tmdb::Error)
    with_tmdb(fake) do
      assert_enqueued_with(job: Films::VerifyJob, args: [ @film ]) { Films::VerifyJob.perform_now(@film) }
    end
    @film.reload
    assert_nil @film.tmdb_id
    assert_nil @film.tmdb_checked_at
  end

  test "discards without a token" do
    log = StringIO.new
    original = Rails.logger
    Rails.logger = ActiveSupport::Logger.new(log)
    with_tmdb(nil) do
      assert_nothing_raised { Films::VerifyJob.perform_now(@film) }
    end
    assert_no_enqueued_jobs
    assert_match "TMDB lookup skipped:", log.string
  ensure
    Rails.logger = original
  end

  test "retries when a concurrent verification took the tmdb id" do
    fake = FakeTmdb.new(searches: { "Vertigo" => [ vertigo ] })
    holder = nil
    release = create_release(film: @film)
    with_tmdb(fake) do
      Thread.current[:tmdb_race] = -> { holder = Film.create!(title: "Vertigo (1958)", year: 1958, tmdb_id: "426") }
      assert_enqueued_with(job: Films::VerifyJob) { Films::VerifyJob.perform_now(@film) }
      assert_nil Thread.current[:tmdb_race]
      perform_enqueued_jobs
    end
    assert_not Film.exists?(@film.id)
    assert_equal holder, release.reload.film
  ensure
    Thread.current[:tmdb_race] = nil
  end

  test "discards a clear match for a film merged away after the job loaded it" do
    Film.where(id: @film.id).delete_all
    with_tmdb(FakeTmdb.new(searches: { "Vertigo" => [ vertigo ] })) do
      assert_nothing_raised { Films::VerifyJob.perform_now(@film) }
    end
    assert_no_enqueued_jobs
    assert_not Film.exists?(tmdb_id: "426")
  end

  test "stores no candidates for a film merged away after the job loaded it" do
    Film.where(id: @film.id).delete_all
    with_tmdb(FakeTmdb.new(searches: { "Vertigo" => [ alike(1), alike(2) ] })) do
      assert_nothing_raised { Films::VerifyJob.perform_now(@film) }
    end
    assert_no_enqueued_jobs
    assert_equal 0, FilmCandidate.count
  end

  test "discards a film verified elsewhere after the job loaded it" do
    Films::Verify.call(Film.find(@film.id), tmdb_movie(id: 99, title: "Vertigo", year: 1958))
    with_tmdb(FakeTmdb.new(searches: { "Vertigo" => [ vertigo ] })) do
      assert_nothing_raised { Films::VerifyJob.perform_now(@film) }
    end
    assert_no_enqueued_jobs
    assert_equal "99", Film.find(@film.id).tmdb_id
  end
end
