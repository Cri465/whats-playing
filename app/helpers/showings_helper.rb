module ShowingsHelper
  BADGE_LABELS = {
    "re_release" => "Re-release",
    "limited" => "Limited",
    "preview" => "Preview",
    "special" => "Special"
  }.freeze

  # Chains publish a rolling two-to-three-week window, so ends_on is the last
  # showing currently known, not a closing date. Rendering it as "ends" would
  # make every healthy engagement look like it is about to close.
  def engagement_window(release)
    start = release.starts_on.strftime("%-d %B")
    return "Showing #{start}" if release.ends_on == release.starts_on

    "Showing #{start} until at least #{release.ends_on.strftime('%-d %B')}"
  end

  def showing_badges(showing)
    [ BADGE_LABELS[showing.release.kind] ].compact + Array(showing.formats)
  end
end
