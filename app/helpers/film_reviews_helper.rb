module FilmReviewsHelper
  # Each chain's next showing of the film with a booking page to open, soonest first.
  # Past and withdrawn showings are left out: their pages are gone.
  def next_bookable_by_chain(film)
    film.releases.flat_map(&:showings)
        .select { |showing| showing.withdrawn_at.nil? && showing.starts_at.future? && safe_booking_url(showing.booking_url) }
        .sort_by(&:starts_at)
        .uniq { |showing| showing.cinema.chain_id }
  end
end
