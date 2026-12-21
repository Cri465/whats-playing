class FakeTmdb
  attr_reader :calls

  def initialize(searches: {}, movies: {})
    @searches = searches
    @movies = movies.dup
    searches.each_value { |list| list.each { |movie| @movies[movie.id] ||= movie } }
    @calls = []
    @error = nil
  end

  def fail_with(error_class)
    @error = error_class
  end

  def search(title:, year: nil)
    @calls << [ :search, title, year ]
    raise @error, "fake failure" if @error

    list = @searches[[ title, year ]] || @searches[title] || []
    list.map do |m|
      Tmdb::SearchResult.new(id: m.id, title: m.title, original_title: m.original_title,
        release_date: m.release_date, poster_path: m.poster_path)
    end
  end

  def movie(id)
    @calls << [ :movie, id ]
    raise @error, "fake failure" if @error

    @movies.fetch(id) { raise Tmdb::Error, "No fake TMDB movie #{id}" }
  end
end

module TmdbHelpers
  def tmdb_movie(id:, title:, year: nil, runtime: nil, original_title: title, overview: nil, certificate: nil, poster_path: nil)
    Tmdb::Movie.new(id:, title:, original_title:, release_date: year && Date.new(year, 6, 1),
      runtime:, overview:, certificate:, poster_path:)
  end

  def with_tmdb(client)
    Tmdb.client = client
    yield
  ensure
    Tmdb.client = nil
  end
end
