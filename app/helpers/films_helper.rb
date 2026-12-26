module FilmsHelper
  FORMAT_LABELS = { "subtitled" => "Subtitled", "relaxed screening" => "Relaxed", "parent & baby" => "Parent & baby" }.freeze

  # A showing format as shown to people. Formats not listed are shown as they are.
  def format_label(format)
    return audio_described_label if format == "audio described"

    FORMAT_LABELS.fetch(format, format)
  end

  private

  def audio_described_label
    safe_join([ tag.span("AD", aria: { hidden: true }), tag.span("Audio described", class: "visually-hidden") ])
  end
end
