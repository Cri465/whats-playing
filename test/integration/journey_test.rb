require "test_helper"
require "rake"

# The whole path: follow cinemas, scrape, sign in, see a week of listings.
class JourneyTest < ActionDispatch::IntegrationTest
  setup do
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

  test "a follower sees a week of listings grouped by day, with a re-release" do
    output = scrape_all
    assert_match(/^picturehouse: succeeded/, output)
    assert_match(/^curzon: succeeded/, output)

    get "/users/sign_in"
    assert_select "form[action='/users/sign_in']"
    post "/users/sign_in", params: { user: { email: @user.email, password: "password123" } }
    assert_redirected_to root_path
    follow_redirect!
    assert_response :success

    get "/showings", params: { days: 7 }
    assert_response :success
    assert_select "section[data-day]", minimum: 2
    assert_select "li", text: /Vertigo/ do
      assert_select "[data-badge]", text: "Re-release"
    end
    assert_select "[data-unmatched-count]", text: "1"
  end

  test "scraping again leaves the number of showings unchanged" do
    assert_changes(-> { Showing.count }) { scrape_all }
    assert_no_changes(-> { Showing.count }) { scrape_all }
  end
end
