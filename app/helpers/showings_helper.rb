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
end
