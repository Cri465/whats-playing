module FilmReviewsHelper
  # Each chain's next showing of the film with a booking page to open, soonest first.
  # Past and withdrawn showings are left out: their pages are gone.
  def next_bookable_by_chain(film)
    film.releases.flat_map(&:showings)
        .select { |showing| showing.withdrawn_at.nil? && showing.starts_at.future? && safe_booking_url(showing.booking_url) }
        .sort_by(&:starts_at)
        .uniq { |showing| showing.cinema.chain_id }
  end

  # The cinemas' own posters for the film, each once, with the names of the chains using it.
  def cinema_posters(film)
    film.film_aliases.select { |film_alias| film_alias.poster_url && film_alias.source_chain }
        .group_by(&:poster_url)
        .transform_values { |film_aliases| film_aliases.map { |film_alias| film_alias.source_chain.name }.uniq.sort.join(", ") }
        .sort_by { |_url, chains| chains }
  end
end
