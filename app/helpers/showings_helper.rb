module ShowingsHelper
  KIND_BADGES = { "re_release" => "Re-release", "limited" => "Limited", "preview" => "Preview", "special" => "Special" }.freeze

  # The release kind (none for wide), then one per format.
  def badges_for(showing)
    [ KIND_BADGES[showing.release.kind], *showing.formats ].compact
  end
end
