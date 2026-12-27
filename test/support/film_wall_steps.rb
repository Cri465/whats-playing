# Steps for the browser tests of how a wall's times load.
module FilmWallSteps
  # In the wall's order, which is the order their times load in.
  def posters(count) = all("a[aria-expanded]", count: count)

  def path_of(poster) = URI(poster[:href]).request_uri

  # The films' times asked for, held or not.
  def asked_for = Replies.requests.grep(%r{\A/films/\d+})

  # Turbo marks a frame busy as it asks, until its reply starts to arrive.
  def assert_loading(count)
    assert_selector "turbo-frame[busy]", visible: :all, count: count
  end
end
