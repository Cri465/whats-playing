module ShowingsHelper
  KIND_BADGES = { "re_release" => "Re-release", "limited" => "Limited", "preview" => "Preview", "special" => "Special" }.freeze

  # The release kind (none for wide), then one per format.
  def badges_for(showing)
    [ KIND_BADGES[showing.release.kind], *showing.formats ].compact
  end

  # `ends_on` is only the last showing known so far, hence "until at least".
  def release_window(release)
    from = l(release.starts_on, format: "%-d %B")
    return "Showing #{from}" if release.ends_on == release.starts_on

    "Showing #{from} until at least #{l(release.ends_on, format: "%-d %B")}"
  end

  # Booking URLs come from other sites, so only http and https are linked.
  def safe_booking_url(url)
    uri = URI.parse(url.to_s)
    url if uri.is_a?(URI::HTTP) && uri.host.present?
  rescue URI::InvalidURIError
    nil
  end

  def kind_options
    [ [ "Everything", "" ] ] + Release::KINDS.map { |kind| [ kind.humanize.sub("Re release", "Re-release"), kind ] }
  end
end
