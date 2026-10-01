require "test_helper"
require "rake"

class AcceptanceTest < ActionDispatch::IntegrationTest
  # The phase 1 success criterion from the spec: seed, import from fixtures,
  # request a week of listings, see re-releases flagged.
  setup do
    load Rails.root.join("db/seeds.rb")
    @user = User.find_by!(email: "you@example.test")
  end

  test "seeds two chains and eight geocoded London venues" do
    assert_equal 2, Chain.count
    assert_equal 8, Cinema.count
    assert_equal 8, Cinema.geocoded.count
    assert Cinema.all.all? { |cinema| cinema.site_slug.present? }
  end

  test "the seeded user follows every cinema, making them all scrapable" do
    assert_equal 8, @user.cinemas.count
    assert_equal 8, Cinema.due_for_refresh.count
  end

  test "importing both chains from fixtures produces listings" do
    runs = Chain.active.map { |chain| Showings::Importer.call(chain: chain) }

    assert runs.all? { |run| run.status == "succeeded" }, runs.map(&:error_message).compact.inspect
    assert_operator Showing.live.count, :>, 0
    assert_operator Release.special_interest.count, :>, 0
  end

  test "the import leaves an unmatched alias for the unknown title" do
    Chain.active.each { |chain| Showings::Importer.call(chain: chain) }

    assert_operator FilmAlias.unmatched.count, :>, 0,
                    "the fixtures deliberately include a title no seeded film matches"
  end

  test "re-importing is idempotent" do
    Chain.active.each { |chain| Showings::Importer.call(chain: chain) }
    before = Showing.count

    Chain.active.each { |chain| Showings::Importer.call(chain: chain) }

    assert_equal before, Showing.count
  end

  test "a week of listings renders with a re-release flagged" do
    Chain.active.each { |chain| Showings::Importer.call(chain: chain) }
    sign_in @user

    get showings_path(radius: 5, days: 7)

    assert_response :success
    assert_select "[data-day]"
    assert_match(/Re-release/, response.body)
  end

  test "the kind filter isolates special interest listings" do
    Chain.active.each { |chain| Showings::Importer.call(chain: chain) }
    sign_in @user

    get showings_path(radius: 25, days: 14, kind: "re_release")

    assert_response :success
    assert_match(/Vertigo/, response.body)
  end

  test "scrape:all runs every active chain" do
    Rails.application.load_tasks if Rake::Task.tasks.empty?
    Rake::Task["scrape:all"].reenable
    Rake::Task["scrape:all"].invoke

    assert_equal Chain.active.count, ScrapeRun.succeeded.count
  end
end
