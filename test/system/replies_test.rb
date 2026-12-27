require "application_system_test_case"

class RepliesTest < ApplicationSystemTestCase
  setup { visit root_path }

  # Fetches a path from the page, which then says how it went.
  def ask_for(path)
    execute_script(<<~JS, path)
      const say = (outcome) => document.body.append(`[${arguments[0]} ${outcome}]`)
      fetch(arguments[0]).then((reply) => {
        say(reply.status)
        reply.text().then(() => say("whole"), () => say("cut off"))
      })
    JS
  end

  # Only these, as the page may ask for its icon at any time.
  def film_requests = Replies.requests.grep(/films/)

  # A held page says nothing, so this looks for it at the server.
  def wait_for_film_requests(count)
    page.document.synchronize { raise Capybara::ExpectationNotMet if film_requests.size < count }
  end

  test "a held page arrives only once released" do
    Replies.hold("/films")
    ask_for "/films"
    ask_for "/films?only=premium"
    assert_text "[/films?only=premium whole]"
    assert_no_text "[/films 200]"

    Replies.release
    assert_text "[/films whole]"
  end

  test "one held page can be released before the others" do
    Replies.hold(/films/)
    ask_for "/films"
    ask_for "/films?only=premium"
    Replies.release("/films?only=premium")
    assert_text "[/films?only=premium whole]"
    assert_no_text "[/films 200]"
  end

  test "a held page gives up waiting by itself" do
    stub_const(Replies, :GIVES_UP_AFTER, 0.1) do
      Replies.hold("/films")
      ask_for "/films"
      assert_text "[/films whole]"
    end
  end

  test "a failed page shows its status, until that's cleared" do
    Replies.fail("/films", status: 503)
    visit films_path
    assert_text "503 Service Unavailable"
    ask_for "/films"
    assert_text "[/films 503]"

    Replies.clear("/films")
    visit films_path
    assert_selector "h1", text: "All films"
  end

  test "a cut-off page starts to arrive, then fails" do
    # Chrome keeps this, so asks next only whether it has changed.
    ask_for "/films"
    assert_text "[/films whole]"
    visit root_path

    Replies.cut_off("/films")
    ask_for "/films"
    assert_text "[/films 200]"
    assert_text "[/films cut off]"
  end

  # When a reply to the page says it was sent.
  def date_sent(path)
    Time.httpdate(evaluate_async_script("fetch(arguments[0]).then((reply) => arguments[1](reply.headers.get('date')))", path))
  end

  test "every reply says it was sent at the test's time, stopped or not" do
    Replies.fail("/films?only=premium")
    Replies.cut_off("/films?only=imax")
    paths = [ "/films", "/films?only=premium", "/films?only=imax" ]
    paths.each { |path| assert_equal Time.zone.local(2027, 6, 1, 12), date_sent(path), path }

    travel_back
    paths.each { |path| assert_in_delta Time.now, date_sent(path), 5, path }
  end

  test "lists what was asked for, held or not, in order" do
    Replies.hold("/films")
    ask_for "/films?only=premium"
    assert_text "[/films?only=premium whole]"
    ask_for "/films"
    wait_for_film_requests 2
    assert_equal [ "/films?only=premium", "/films" ], film_requests
  end

  test "a reset lets a held page go and forgets everything" do
    Replies.hold("/films")
    Replies.fail("/films?only=premium")
    ask_for "/films"
    ask_for "/films?only=premium"
    assert_text "[/films?only=premium 500]"
    wait_for_film_requests 2

    Replies.reset
    assert_empty film_requests
    assert_text "[/films whole]"
    ask_for "/films?only=premium"
    assert_text "[/films?only=premium 200]"
  end

  # Five is also more than Capybara's own server would take at once.
  test "pages still held when a test ends don't sign the next one in" do
    Replies.hold(/films/)
    5.times { |number| ask_for "/films?number=#{number}" }
    wait_for_film_requests 5

    # What ends a test.
    before_teardown
    Capybara.reset_sessions!

    visit films_path
    assert_link "Sign in"
    assert_no_button "Sign out"
  end
end
