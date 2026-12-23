# UK postcodes, looked up on postcodes.io.
module Postcodes
  # The lookup itself failed, as opposed to the postcode not existing.
  class Error < StandardError; end

  FULL = /\A[A-Z]{1,2}\d[A-Z\d]? *\d[A-Z]{2}\z/
  FIRST_HALF = /\A[A-Z]{1,2}\d[A-Z\d]?\z/

  def self.tidy(text) = text.to_s.strip.upcase

  # Whether the text looks like a postcode, or the first half of one. "HU1 2" is
  # neither: without its space it would be HU12, somewhere else.
  def self.postcode?(text) = tidy(text).match?(Regexp.union(FULL, FIRST_HALF))
end
