require "test_helper"

class Showings::RefreshChainJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  test "runs on the within_1_hour queue" do
    assert_equal "within_1_hour", Showings::RefreshChainJob.queue_name
  end

  test "queues a forced cinema job per followed cinema" do
    chain = create_chain
    one = followed(chain, "one")
    two = followed(chain, "two")
    followed(chain, "muted", muted: true)
    create_cinema(chain: chain, site_slug: "unfollowed")

    calls = []
    original = Showings::Importer.method(:call)
    Showings::Importer.define_singleton_method(:call) { |**kwargs| calls << kwargs }
    begin
      assert_enqueued_jobs 2, only: Showings::RefreshCinemaJob do
        Showings::RefreshChainJob.perform_now(chain.slug)
      end
    ensure
      Showings::Importer.define_singleton_method(:call, original)
    end

    assert_empty calls
    jobs = enqueued_jobs.select { _1["job_class"] == "Showings::RefreshCinemaJob" }
    assert_equal [ "within_1_hour" ], jobs.map { _1["queue_name"] }.uniq
    assert_equal [ true ], jobs.map { _1["arguments"].last["force"] }.uniq
    assert_equal [ one.id, two.id ].sort, jobs.map { _1["arguments"].first["_aj_globalid"].split("/").last.to_i }.sort
  end

  test "queues nothing for a chain with no followed cinemas" do
    chain = create_chain
    create_cinema(chain: chain, site_slug: "a")
    assert_no_enqueued_jobs { Showings::RefreshChainJob.perform_now(chain.slug) }
  end

  test "ignores an unknown slug" do
    assert_no_enqueued_jobs { Showings::RefreshChainJob.perform_now("nope") }
  end

  test "ignores an inactive chain" do
    chain = create_chain(active: false)
    followed(chain, "a")
    assert_no_enqueued_jobs { Showings::RefreshChainJob.perform_now(chain.slug) }
  end

  private

  def followed(chain, slug, muted: false)
    cinema = create_cinema(chain: chain, site_slug: slug)
    UserCinema.create!(user: create_user, cinema: cinema, muted: muted)
    clear_enqueued_jobs # the follow's own refresh; these tests look only at the chain job's
    cinema
  end
end
