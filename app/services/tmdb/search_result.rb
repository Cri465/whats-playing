module Tmdb
  SearchResult = Data.define(:id, :title, :original_title, :release_date, :poster_path) do
    def year = release_date&.year
  end
end
