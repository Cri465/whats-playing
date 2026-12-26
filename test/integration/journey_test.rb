require "test_helper"
require "rake"

# The whole path: follow cinemas, scrape, sign in, see what is on and when.
class JourneyTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2027, 6, 1, 12) # the sample listings are dated from today
    Rails.application.load_tasks unless Rake::Task.task_defined?("scrape:all")
    @user = users(:jo)
    # Leaves the chains whose sample listings are files.
    chains(:odeon, :vue).each { |chain| chain.update!(active: false) }
    picturehouse = Chain.create!(name: "Picturehouse", slug: "picturehouse", scraper_key: "fixture", base_url: "https://www.picturehouses.com")
    { picturehouse => %w[the-ritzy clapham-picturehouse hackney-picturehouse crouch-end-picturehouse],
      chains(:curzon) => %w[soho bloomsbury mayfair aldgate] }.each do |chain, site_slugs|
      site_slugs.each { |site_slug| @user.follow(chain.cinemas.create_with(name: site_slug.titleize).find_or_create_by!(site_slug: site_slug)) }
    end
    { "The Thing" => 1982, "2001: A Space Odyssey" => 1968, "Stalker" => 1979,
      "Dune: Part Two" => 2024, "Anora" => 2024 }.each { |title, year| Film.create!(title: title, year: year) }
  end

  def scrape_all
    task = Rake::Task["scrape:all"]
    task.reenable
    capture_io { task.invoke }.first
  end

  test "a follower sees the films on a day, and a re-release's times" do
    output = scrape_all
    assert_match(/^picturehouse: succeeded/, output)
    assert_match(/^curzon: succeeded/, output)

    get "/users/sign_in"
    assert_select "form[action='/users/sign_in']"
    post "/users/sign_in", params: { user: { email: @user.email, password: "password123" } }
    assert_redirected_to root_path
    follow_redirect!
    assert_response :success

    assert_select ".film-card__title", count: 0 # nothing sampled for today

    get "/", params: { day: "2027-06-03" }
    assert_response :success
    assert_select ".film-card__title", "Vertigo"
    assert_select "[data-unmatched-count]", count: 0

    get css_select("a.film-card__link").find { |link| link.text.strip == "Vertigo" }["href"]
    assert_response :success
    assert_select "h1", "Vertigo"
    assert_select ".film-times__kind", "Re-release"
    assert_select ".film-times__cinema h2", "The Ritzy"
    assert_select ".showtime__time", "19:30"

    @user.update!(admin: true)
    get "/"
    assert_select "[data-unmatched-count]", "1"
  end

  test "scraping again leaves the number of showings unchanged" do
    assert_changes(-> { Showing.count }) { scrape_all }
    assert_no_changes(-> { Showing.count }) { scrape_all }
  end
end
