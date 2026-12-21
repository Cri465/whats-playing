module Tmdb
  Movie = Data.define(:id, :title, :original_title, :release_date, :runtime, :overview, :certificate, :poster_path) do
    def year = release_date&.year
  end
end
