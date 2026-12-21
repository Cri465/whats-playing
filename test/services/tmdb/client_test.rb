require "test_helper"

class Tmdb::ClientTest < ActiveSupport::TestCase
  BASE = "https://api.themoviedb.org/3"

  setup do
    @sleeps = []
    @client = Tmdb::Client.new(token: "t0ken", sleeper: ->(seconds) { @sleeps << seconds })
  end

  def json(body = nil, status: 200, headers: {}, **rest)
    body ||= rest
    { status:, body: body.to_json, headers: { "Content-Type" => "application/json" }.merge(headers) }
  end

  def result(id, release_date = "2003-10-09")
    { id:, title: "Elf", original_title: "Elf", release_date:, poster_path: "/elf.jpg" }
  end

  def movie_body(release_dates)
    { id: 10719, title: "Elf", original_title: "Elf", release_date: "2003-10-09", runtime: 97,
      overview: "Buddy…", poster_path: "/elf.jpg", release_dates: { results: release_dates } }
  end

  test "search sends the bearer token and query and returns results" do
    stub_request(:get, "#{BASE}/search/movie")
      .with(query: { query: "Elf", include_adult: "false" }, headers: { "Authorization" => "Bearer t0ken" })
      .to_return(json(results: [ result(10719), result(2, "") ]))

    results = @client.search(title: "Elf")

    assert_equal Tmdb::SearchResult.new(id: 10719, title: "Elf", original_title: "Elf",
      release_date: Date.new(2003, 10, 9), poster_path: "/elf.jpg"), results.first
    assert_nil results.second.release_date
    assert_nil results.second.year
  end

  test "search passes the year when given" do
    stub = stub_request(:get, "#{BASE}/search/movie")
      .with(query: { query: "Elf", include_adult: "false", year: "2003" })
      .to_return(json(results: []))

    assert_equal [], @client.search(title: "Elf", year: 2003)
    assert_requested stub
  end

  test "search returns at most 20 results" do
    stub_request(:get, "#{BASE}/search/movie").with(query: hash_including({}))
      .to_return(json(results: (1..25).map { |i| result(i) }))

    assert_equal 20, @client.search(title: "Elf").size
  end

  test "movie returns details with the GB theatrical certificate" do
    stub_request(:get, "#{BASE}/movie/10719").with(query: { append_to_response: "release_dates" })
      .to_return(json(movie_body([
        { iso_3166_1: "US", release_dates: [ { type: 3, certification: "PG" } ] },
        { iso_3166_1: "GB", release_dates: [ { type: 4, certification: "U" }, { type: 3, certification: "PG" } ] }
      ])))

    movie = @client.movie(10719)

    assert_equal "PG", movie.certificate
    assert_equal 97, movie.runtime
    assert_equal 2003, movie.year
  end

  test "movie falls back to any GB certificate, else nil" do
    stub_request(:get, "#{BASE}/movie/1").with(query: hash_including({}))
      .to_return(json(movie_body([ { iso_3166_1: "GB", release_dates: [ { type: 4, certification: "U" } ] } ])))
    stub_request(:get, "#{BASE}/movie/2").with(query: hash_including({}))
      .to_return(json(movie_body([ { iso_3166_1: "US", release_dates: [ { type: 3, certification: "PG" } ] } ])))

    assert_equal "U", @client.movie(1).certificate
    assert_nil @client.movie(2).certificate
  end

  test "movie turns a zero runtime and blank overview into nil" do
    stub_request(:get, "#{BASE}/movie/1").with(query: hash_including({}))
      .to_return(json(movie_body([]).merge(runtime: 0, overview: "")))

    movie = @client.movie(1)

    assert_nil movie.runtime
    assert_nil movie.overview
  end

  test "a 401 raises Tmdb::Unauthorized" do
    stub_request(:get, "#{BASE}/movie/1").with(query: hash_including({})).to_return(json({}, status: 401))

    assert_raises(Tmdb::Unauthorized) { @client.movie(1) }
  end

  test "a 500 raises Tmdb::Error" do
    stub_request(:get, "#{BASE}/movie/1").with(query: hash_including({})).to_return(json({}, status: 500))

    assert_raises(Tmdb::Error) { @client.movie(1) }
  end

  test "a timeout raises Tmdb::Error" do
    stub_request(:get, "#{BASE}/movie/1").with(query: hash_including({})).to_timeout

    assert_raises(Tmdb::Error) { @client.movie(1) }
  end

  test "an SSL failure raises Tmdb::Error" do
    stub_request(:get, "#{BASE}/movie/1").with(query: hash_including({})).to_raise(Faraday::SSLError)

    assert_raises(Tmdb::Error) { @client.movie(1) }
  end

  test "a 429 waits for Retry-After and tries once more" do
    stub_request(:get, "#{BASE}/search/movie").with(query: hash_including({}))
      .to_return(json({}, status: 429, headers: { "Retry-After" => "3" }))
      .then.to_return(json(results: [ result(1) ]))

    assert_equal 1, @client.search(title: "Elf").size
    assert_equal [ 3 ], @sleeps
  end

  test "two 429s raise Tmdb::Error" do
    stub_request(:get, "#{BASE}/search/movie").with(query: hash_including({}))
      .to_return(json({}, status: 429, headers: { "Retry-After" => "1" }))

    assert_raises(Tmdb::Error) { @client.search(title: "Elf") }
  end

  test "Retry-After is capped at 10 seconds" do
    stub_request(:get, "#{BASE}/search/movie").with(query: hash_including({}))
      .to_return(json({}, status: 429, headers: { "Retry-After" => "60" }))
      .then.to_return(json(results: []))

    @client.search(title: "Elf")

    assert_equal [ 10 ], @sleeps
  end

  test "a 200 with unparseable JSON raises Tmdb::Error" do
    stub_request(:get, "#{BASE}/movie/1").with(query: hash_including({}))
      .to_return(status: 200, body: "<html>", headers: { "Content-Type" => "application/json" })

    assert_raises(Tmdb::Error) { @client.movie(1) }
  end

  test "a 200 with a JSON body that is not an object raises Tmdb::Error" do
    stub_request(:get, "#{BASE}/movie/1").with(query: hash_including({})).to_return(json([]))

    assert_raises(Tmdb::Error) { @client.movie(1) }
  end
end
