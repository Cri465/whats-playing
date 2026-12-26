module Locations
  # What a search came to: the location to use, if one stands out, and the
  # others it may have meant.
  Found = Data.define(:best, :others)
end
