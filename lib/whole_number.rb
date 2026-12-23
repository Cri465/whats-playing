# Whole numbers from what someone typed or put in the page address.
module WholeNumber
  # Anything that isn't a finite number falls back to the default; the rest is
  # truncated to a whole number and kept within the range.
  def self.parse(value, default:, range:)
    number = Float(value)
    return default unless number.finite?

    number.to_i.clamp(range)
  rescue ArgumentError, TypeError
    default
  end
end
