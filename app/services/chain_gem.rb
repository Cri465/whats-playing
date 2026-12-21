# The settings of one chain's gem: where it lists, which film id scheme it uses,
# how to get its token (a lambda, empty when it needs none), and how a gem cinema is named here.
ChainGem = Data.define(:slug, :name, :base_url, :namespace, :film_scheme, :token, :cinema_name) do
  # A chain's scraper key is its slug.
  def scraper_key = slug
end
