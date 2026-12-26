module ShowingsHelper
  KIND_BADGES = { "re_release" => "Re-release", "limited" => "Limited", "preview" => "Preview", "special" => "Special" }.freeze

  # Booking URLs come from other sites, so only http and https are linked.
  def safe_booking_url(url)
    uri = URI.parse(url.to_s)
    url if uri.is_a?(URI::HTTP) && uri.host.present?
  rescue URI::InvalidURIError
    nil
  end
end
