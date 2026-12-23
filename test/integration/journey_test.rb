require "test_helper"
require "rake"

# The whole path: follow cinemas, scrape, sign in, see a week of listings.
class JourneyTest < ActionDispatch::IntegrationTest
  include EmptyDatabase
  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("scrape:all")
    @user = create_user(email: "you@example.test")
    { "picturehouse" => %w[the-ritzy clapham-picturehouse hackney-picturehouse crouch-end-picturehouse],
      "curzon" => %w[soho bloomsbury mayfair aldgate] }.each do |slug, site_slugs|
      chain = create_chain(slug: slug)
      site_slugs.each { |site_slug| @user.follow(create_cinema(chain: chain, site_slug: site_slug)) }
    end
    { "Vertigo" => 1958, "The Thing" => 1982, "2001: A Space Odyssey" => 1968, "Stalker" => 1979,
      "Dune: Part Two" => 2024, "Anora" => 2024 }.each { |title, year| create_film(title: title, year: year) }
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
    post "/users/sign_in", params: { user: { email: "you@example.test", password: "password123" } }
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
    scrape_all
    count = Showing.count
    assert_operator count, :>, 0
    scrape_all
    assert_equal count, Showing.count
  end
end
