require "test_helper"
require "rake"

# The "Done when" path: seed, scrape, sign in, see a week of listings.
class JourneyTest < ActionDispatch::IntegrationTest
  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("scrape:all")
    # The seeds add the ODEON chain; its real scraper would reach the network.
    @original_odeon = Scrapers::Registry.scrapers["odeon"]
    Scrapers::Registry.register("odeon", EmptyOdeon)
    load Rails.root.join("db/seeds.rb")
  end

  teardown do
    Scrapers::Registry.register("odeon", @original_odeon)
  end

  class EmptyOdeon < Scrapers::Base
    def fetch_showings(_cinemas, from:, to:) = []
    def listings_url(_cinema) = nil
  end

  def scrape_all
    task = Rake::Task["scrape:all"]
    task.reenable
    capture_io { task.invoke }.first
  end

  test "the seeded user sees a week of listings grouped by day, with a re-release" do
    output = scrape_all
    assert_match(/^picturehouse: succeeded/, output)
    assert_match(/^curzon: succeeded/, output)
    assert_match(/^odeon: succeeded/, output)

    get "/users/sign_in"
    assert_select "form[action='/users/sign_in']"
    post "/users/sign_in", params: { user: { email: "you@example.test", password: "password123" } }
    assert_redirected_to root_path
    follow_redirect!
    assert_response :success

    get "/showings", params: { radius: 5, days: 7 }
    assert_response :success
    assert_select "section[data-day]", minimum: 2
    assert_select "li", text: /Vertigo/ do
      assert_select "[data-badge]", text: "Re-release"
    end
    assert_select "[data-unmatched-count]", text: "1"
  end

  test "scraping again leaves the number of showings unchanged" do
    scrape_all
    count = Showing.count
    assert_operator count, :>, 0
    scrape_all
    assert_equal count, Showing.count
  end
end
